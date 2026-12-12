# Void Wi-Fi sharing protocol, version 1

How one Void carries files to another on the same local network. Any Void (macOS today, Windows later) that follows
this can send to and receive from any other. `Sources/Share.swift` is the reference implementation, and
`Void --test-share` prints the test vector below.

## Finding each other

- DNS-SD (Bonjour) service type `_voidshare._tcp`, in the local domain.
- Instance name: the Void's name as people see it (at most 64 characters, one line). It's chosen by the user; the
  default is `Void` plus four hex digits, never the computer's or the person's name.
- TXT record: `v=1` (protocol version) and `id=<random UUID>` (stable per install, used to skip yourself).
- A browser ignores services whose `v` isn't one it speaks.

## Connection and frames

- The sender opens a TCP connection to the receiver.
- Everything is sent in **frames**: a 4-byte big-endian unsigned length `L` (1 ≤ L ≤ 4 MiB), then `L` bytes.
  A frame claiming more than 4 MiB closes the connection.

## Handshake (plain frames)

1. Sender → receiver: a **commit**, UTF-8 JSON: `{"hash":"<base64>","type":"commit","v":1}`, where `hash` is the
   SHA-256 of the exact hello bytes the sender will send in step 3. This stops the sender from choosing its key after
   seeing the receiver's, which would let someone in the middle make the codes below match.
2. Receiver → sender: a **hello**, UTF-8 JSON:
   `{"id":"<uuid>","key":"<base64>","name":"<name>","type":"hello","v":1}`
   `key` is a fresh P-256 public key for this connection only, in uncompressed X9.63 form
   (65 bytes: `0x04 ‖ X ‖ Y`), base64 with padding.
3. Sender → receiver: its own hello, same shape, its own fresh key. The receiver checks that its SHA-256 equals the
   commit's `hash`, and closes the connection if not.
4. Each side computes:
   - `Z` = ECDH shared secret on P-256: the 32-byte X coordinate.
   - `salt` = SHA-256(`senderHello ‖ receiverHello`), using **the exact bytes of both hello frames as they were sent**
     (don't re-serialize: JSON encoders differ, for example in escaping `/`).
   - `kS` = HKDF-SHA256(IKM `Z`, salt, info `"void-share v1 sender"`, 32 bytes): sender → receiver.
   - `kR` = HKDF-SHA256(IKM `Z`, salt, info `"void-share v1 receiver"`, 32 bytes): receiver → sender.
   - `code` = HKDF-SHA256(IKM `Z`, salt, info `"void-share v1 code"`, 4 bytes), read as a big-endian unsigned
     32-bit number, modulo 10000, written as 4 digits with leading zeros. Both screens show it; matching codes mean
     nobody is in the middle (an attacker has a 1 in 10,000 chance).
5. A side that receives a commit or hello with a `v` it doesn't speak closes the connection.
6. Optional: a hello may also carry `"ik":"<base64>"`, the Void's **long-term** P-256 signing public key (X9.63,
   65 bytes). It stays the same across connections and is how two Voids recognise each other (see
   "Remembering a Void"). Readers ignore fields they don't know, so hellos with and without `ik` interoperate.

## Timeouts

- The handshake and offer must finish within 15 seconds.
- A receiver gives the person 120 seconds to answer, then declines.
- During a transfer, either side closes the connection after 30 seconds without progress.
- After a person declines, the receiver turns away offers from the same `id` for 30 seconds without asking again.

## Sealed frames

After the hellos, every frame body is AES-256-GCM:

- Key: `kS` for frames the sender writes, `kR` for frames the receiver writes.
- Nonce (12 bytes): 4 zero bytes, then a 64-bit big-endian counter. Each direction counts its own frames from 0.
- No additional authenticated data.
- Frame body = ciphertext ‖ 16-byte tag. A frame that doesn't open closes the connection.
- The plaintext's first byte is its kind: `0x01` = a UTF-8 JSON message, `0x02` = file bytes.

## Messages

1. Sender → **offer**:
   ```json
   {"type":"offer","name":"<sender's name>","style":"frost","stage":2,
    "total":1234,"files":[{"path":"Holiday/Film.mp4","size":1200},{"path":"notes.txt","size":34}]}
   ```
   - `path`: relative, `/`-separated, NFC. No empty parts, no `.` or `..`, no leading `/`, no `\`, no control
     characters, each part at most 255 UTF-8 bytes, the whole at most 1024.
   - No two paths may be equal ignoring case, and no file may also be a folder of another path.
   - `size`: bytes, 0 to 2⁴⁰. `total` is their sum. At most 10,000 files.
   - `style` and `stage` say how the sender's Void looks (receivers may show a visitor in that skin).
   An offer that breaks any rule is answered with a decline (`invalid`).
2. Receiver → `{"type":"accept"}` or `{"type":"decline","reason":"…"}`. Reasons: `declined` (the person said no or
   didn't answer), `busy` (another delivery is running, or the receiver is hidden or in a call), `space` (not enough
   free space), `invalid`, `cancelled`.
3. After an accept, the sender sends each file's bytes **in the order of the offer**, as `0x02` frames of at most
   1 MiB of data. A file of size 0 has no data frames. The receiver refuses any frame that would go past a file's size.
4. Sender → `{"type":"done"}`. Receiver, once every file is safely written → `{"type":"received"}`.
5. Either side may close the connection at any time to stop. A receiver removes everything it created for an
   unfinished delivery.

## Remembering a Void

Optional, and only when **both** hellos carried a valid `ik`. Otherwise everything is exactly as above and the code is
always shown. Nothing here changes `v`.

- `T` = SHA-256(`senderHello ‖ receiverHello`), the exact hello bytes as sent (the same as `salt`).
- A **proof** is an ECDSA P-256 / SHA-256 signature, with the long-term private key, over the bytes of a role label
  followed by `T`. It's encoded raw (`r ‖ s`, 32 + 32 bytes), base64 with padding. The labels are
  `"void-share v1 receiver proof"` and `"void-share v1 sender proof"`, so one side's proof can't stand in for the
  other's.
- The **fingerprint** of a long-term key is SHA-256 of its X9.63 bytes, in lowercase hex.

The order, inside sealed frames:

1. Receiver → `{"type":"proof","sig":"<base64>","knows":true|false}` before anything else. `knows` says whether the
   receiver already remembers the sender's fingerprint.
2. The sender checks the proof against the receiver's `ik` **before it sends the offer**, because the offer carries
   file names. A proof that doesn't verify closes the connection.
3. The sender adds `"proof"` (its own signature, sender label) and `"knows"` to the offer. The receiver checks the
   proof and declines with `invalid` if it doesn't verify, before showing anything to the person.
4. The code may be left off **only when both sides know each other**: the receiver knows the sender's fingerprint and
   the offer says `"knows":true`, and the sender knows the receiver's and the proof said `"knows":true`. The person
   is still asked to accept every time.
5. A side **remembers** the other's fingerprint (with the name it used) only after a delivery that ended with
   `received`: never on connect, decline, cancel or failure. Ids and names are never trusted on their own, since
   anyone on the network can copy them.
6. A Void whose name matches one that's remembered, but whose key is different or missing, gets the code with a
   warning ("not the Void you know").
7. The macOS Void keeps its long-term private key in a file only the user can read
   (`~/Library/Application Support/Void/identity.key`, 0600), and the remembered fingerprints in its settings.
   "Forget" on the Behaviour page removes one.

ECDSA signatures are randomised, so there is no fixed test vector for proofs: a correct implementation's proof
verifies with the other side's `ik`, and stops verifying if the label, `T` or the key changes
(`Void --test-share` checks all three).

## Visits (waves and notes)

Optional, for Voids that remember each other. After the handshake and both proofs (as in "Remembering a Void"),
the sender sends a **visit** instead of an offer:

```json
{"type":"visit","name":"<sender's name>","style":"frost","stage":2,"kind":"wave","text":"","proof":"<base64>","knows":true}
```

- `kind` is `wave` or `note`. A note's `text` is one line: no control characters, no bidirectional-override
  characters, at most 80 characters (longer is cut). A wave's `text` is empty.
- A sender sends a visit only when both sides know each other (its own `knows` and the receiver proof's `knows`);
  otherwise it closes the connection without sending anything.
- The receiver shows it only if the sender's proof verifies, it remembers the sender's fingerprint, and `knows` is
  `true`. Otherwise it answers `{"type":"decline","reason":"unknown"}` (or `invalid` for a bad proof or visit)
  without showing anything.
- Other declines: `off` (the person turned visits off), `busy` (hidden, in a call, a delivery coming in, or this Void
  visited less than 10 seconds ago).
- Shown → `{"type":"received"}`. There is no accept step, and a visit **never** makes either side remember the other.
- A receiver that predates visits answers `{"type":"decline","reason":"invalid"}`.

## Receiving side rules

- Nothing is written before the person accepts.
- Files never overwrite anything: a top-level name that exists gets ` 2`, ` 3`… before the extension, like Finder.
- Data is written to `<name>.voidpart` and renamed when complete.
- Received files are marked as downloaded (macOS: `com.apple.quarantine`; Windows: the Mark of the Web), so the
  system still checks anything opened from them.
- The macOS Void saves deliveries into its Pocket (`~/Library/Application Support/Void/Pocket`).

## Test vector

Private keys (raw P-256 scalars): sender = 32 bytes of `0x11`, receiver = 32 bytes of `0x22`.

Sender hello (exact bytes):
```
{"id":"sender-id","key":"BAIX5hfwtkQ5KCePlpmeaaI6TywVK99tbN9m5bgCgtTtGUp968uXcS0t2jyoWqh2Wlb0X8dYWZZS8ol8ZTBuV5Q=","name":"Sender","type":"hello","v":1}
```
Receiver hello (exact bytes, note the escaped slashes):
```
{"id":"receiver-id","key":"BNZak5d8qj0bCBhS\/1ennkZfFmBXcwS66tUF3TpIWJzzUBheiVNy32Ih6joTdVfkc\/3bZ1XwW9UHw8Uz\/OnJEoU=","name":"Receiver","type":"hello","v":1}
```
Results:
- `kS` = `826f34e4d9d08d6dda22db66257c0a13c41b0e34e17869a20908908006c65faf`
- `kR` = `92f9fe374710a9a5a72e917b6e2d986aa68270ff27c853917c442e07cb818dd3`
- `code` = `5806`
- The sender's first sealed frame, for plaintext `0x01` ‖ `{"type":"done"}` with counter 0, has body
  `9bdedeb3633a428ea70045e4374c197fa7547d17bebea2344a0aea109e969774`.
