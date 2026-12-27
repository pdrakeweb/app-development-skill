# Device Sync Without a Server: an Encrypted Log Shared by a Group's Own Devices

A design for keeping several devices in step with no server of your own: one person's phone and tablet, a
household, or a small team. Every device keeps its own encrypted, append-only log; the devices swap logs
directly when they can find each other, and through a file or a shared folder when they can't. Nothing
readable ever leaves a device. It is written to be reproduced: the shapes, sizes and timeouts are the ones
that shipped.

**Where it comes from:** one app, built and released many times and used daily, on two devices. Each part
below says how far it was proven (§12). Where the source assumed exactly two devices, the text says what
changes for more (§9). The platform skill's overlay of this file has the platform's APIs, permissions and
background-work rules.

**When to choose it:** the data is private, the group is small and known, and you don't want to run or pay
for a server. **When not to:** strangers share data, devices must be removed with certainty (§3, "What one
key doesn't protect"), or people expect sync to work instantly with no device nearby and no shared folder.

**Contents:** [1 · The parts](#1--the-parts) · [2 · Records: one log per device](#2--records-one-log-per-device) ·
[3 · Keys](#3--keys) · [4 · Adding a device](#4--adding-a-device) ·
[5 · One authenticated session](#5--one-authenticated-session) · [6 · Transports](#6--transports) ·
[7 · Large items](#7--large-items) · [8 · When to sync, and what it says](#8--when-to-sync-and-what-it-says) ·
[9 · More than two devices](#9--more-than-two-devices) · [10 · Testing](#10--testing) ·
[11 · Traps](#11--traps) · [12 · Evidence](#12--evidence)

---

## 1 · The parts

| Part | What it does |
|---|---|
| Per-device logs (§2) | Each device appends only to its own log of immutable, sealed events. State is a fold over all logs |
| One group key (§3) | 256 random bits shared by the group, with subkeys for sealing, proving and blinding |
| Adding a device (§4) | In person: a QR code or a typed code, the same six digits on both screens, the key sent only after both confirm |
| One session (§5) | The same authenticated, encrypted exchange on every direct transport |
| Transports (§6) | Local network, a nearby radio link, a sealed file sent by the person's messaging app, a shared cloud folder, an optional ciphertext relay |
| Large items (§7) | Photos, video and files never go in the log: the log holds metadata and a hash, and the item moves beside it |

---

## 2 · Records: one log per device

- **Each device appends only to its own log.** An install gets a random device id, fresh on every join,
  restore or start-over, so it never reuses an older install's slots. Sequence numbers start at 1 with no
  gaps. There is no shared mutable document, so storage never has to merge.
- **Records are immutable events.** A replace is a new event; a delete is a tombstone. Some tombstones are
  final: once a large item is removed, a later "added" with the same id is ignored.
- **A stored record is `{deviceId, seq, at, blob}`,** the blob sealed (§3). The outer `at` isn't
  authenticated, so readers take the time from inside the seal.
- **State is a pure fold** over every device's events, ordered by `(at, deviceId, seq)`. Stamp `at` like a
  Lamport clock: `max(now, newest time in the local log + 1)`. Then anything a device had seen when it wrote
  folds before its write, even when its clock runs behind. Test it with a skewed clock.
- **A record that opens but doesn't parse** (a type from a newer version) is kept and skipped; the upgraded
  app reads it later. A record that fails authentication is dropped and counted.
- **Duplicates are ignored** on ingest: insert-or-ignore on `(deviceId, seq)`.
- **A clash is never silent.** The same slot with different bytes means two writers used one device id. Say
  "two different versions of record #n from one device", and fix it by re-adding that device, which gives it
  a fresh id.
- **High-water marks per device:** `contiguous` (the highest seq with nothing missing below it), `top`, and
  the seqs held above the first gap. Devices advertise `contiguous`, and the sender resends everything above.
- **Gaps are asked for again:** in a session simply by advertising marks; on a relay, up to 16 missing records
  by id per round. **A gap that lasts an hour becomes a visible sync problem,** naming the missing record.

---

## 3 · Keys

**Everything is symmetric except adding a device.** AES-256, SHA-256 and HKDF are the best-analysed parts of
the field, and a quantum search still leaves about 128 bits. Devices that met in person need no public keys
afterwards: each sync proves the key with a MAC and derives fresh session keys from it. Only the pairing
could be recorded now and broken later, so that step is hybrid (§4). **The rule:** any new public-key step is
paired with a post-quantum scheme.

- **The group key K:** 256 random bits, made on the first device. Nothing comes from a passphrase except the
  short pairing code.
- **Subkeys:** HKDF-SHA256 with a fixed, versioned salt (`<app>-v1`) and one info label each:
  - **data key:** seals every record and every synced blob;
  - **auth key:** proves K in sessions, MACs relay records, derives session and file keys, day tags and
    ports;
  - **index key:** blinds the ids a relay can see: group id → `hex(HMAC(index, groupId))[:32]`, device id the
    same, cut to 16.
- **The sealed format:** AES-256-GCM, bytes `version(1) ‖ nonce(12, random) ‖ ciphertext ‖ tag(16)`.
  **Associated data:** `groupId|deviceId|seq`. A relay or a device without K can't move a record to another
  slot, replay it or forge one, and the stored form is the synced form.
- **K is wrapped by a hardware key that works only while the device is unlocked.** A background run while it
  is locked has no key: it skips and records "deferred", never a key error. Moving to a new wrapping key:
  open each entry under whichever key wrapped it, and delete the old key only after the re-wrapped copy reads
  back.
- **The recovery code:** K plus a 2-byte checksum (the first two bytes of SHA-256(K)), in Crockford base32
  (`0123456789ABCDEFGHJKMNPQRSTVWXYZ`), 55 characters in groups of four. Decoding forgives case and
  look-alikes (O→0, I and L→1, U→V) and rejects a bad checksum ("look for a typo"). Print it with the group
  id; offer to save it to the platform's password manager (group id as username, code as password).

### What one key doesn't protect

Say this plainly in the app's privacy notes.

- **Anyone with K can read everything and write as any device:** from a device taken while unlocked, a
  compromised device, or the recovery sheet.
- **There is no revocation.** A replaced device gets a new id but the same K.
- **Detection only:** every device warns when a new device joins in an existing device's place, or when a
  device writes without introducing itself. Records are never refused. A forger reusing a real device id
  eventually collides on a seq and shows as a clash.
- **Don't turn on a relay** if a device or the sheet may be in someone else's hands.

**The upgrade path, as one change** (design only): per-device signing keys carried in the pairing transcript,
hybrid from the start (Ed25519 + ML-DSA); signatures checked on ingest; admission co-signed by an existing
device or announced by every device; removal with a per-device seq cutoff; and a re-key (a new K, history
re-sealed) as the line after which unsigned records are refused.

**When to change the crypto:** X25519 broken: consider re-keying groups paired before the hybrid. ML-KEM
broken: update the library. Any doubt about AES-GCM, SHA-256 or HKDF: a new sealed-format version, re-sealed
on upgrade (every format carries a version byte for this).

---

## 4 · Adding a device

In person, a device already in the group (the inviter, holding K) adds a new one (the joiner). One person
adding their own tablet confirms on both screens; two people each confirm on their own.

**The invite:**

- **A QR code,** screenshots blocked, valid 10 minutes, single use. It carries a version, the group id, a
  one-time 128-bit secret `s`, the inviter's ephemeral X25519 public key, its local addresses, the sync
  settings, and an expiry. Encoded as `<APP>1:` + base64url(JSON), which is also the "long code".
- **Or a short typed code:** 9 random Crockford base32 symbols (45 bits) plus 1 check symbol, shown
  `XXXXX-XXXXX`. Check symbol = alphabet[(Σ (i+1)·value_i) mod 31]: it catches any single wrong symbol and any
  swap of neighbours. `s = PBKDF2-HMAC-SHA256(code, fixed salt, 100,000 rounds, 128 bits)`, about 20 GPU-years
  to search offline. QR, long code and short code are the same invite.
- **Keys from `s`** (HKDF, one label each): a query key, an invite key, a handshake key, the relay mailbox id
  (`hex(HMAC(s, label))[:32]`), and a local service name (a generic prefix plus 16 bits).

**Finding the inviter:** from a QR, dial the addresses in it. From a short code, browse the local network for
up to 8 s and try up to 8 endpoints, sending `nonce16 ‖ HMAC(queryKey, label ‖ nonce)`; the inviter answers
only a valid MAC, with the invite sealed under the invite key and bound to that nonce. The relay mailbox is
the fallback.

**The handshake** (each frame `{v, step, sealed}`, length-prefixed, at most 64 KiB; sealed under the handshake
key with the label, version, step and session as associated data):

1. **Joiner → inviter, COMMIT:** `C = H(label, v, groupId, s, invPub, joinPub, nJ)`, with `nJ` 32 random
   bytes.
2. **Inviter → joiner, NONCE:** a fresh `nI` (32 bytes) and a fresh ML-KEM-768 encapsulation key (1,184
   bytes), drawn only after a commitment opened, and once per invite.
3. **Joiner → inviter, REVEAL:** `joinPub ‖ nJ ‖ ct` (`ct` 1,088 bytes). The inviter refuses unless they hash to
   `C`.

**Six digits on both screens:**

- Transcript `T = H(label, v, groupId, s, invPub, joinPub, nI, nJ, C, encapKey)`, length-prefixed SHA-256.
- Digits = `HKDF(X25519 shared secret, salt = T, label)`, 8 bytes, sign bit masked, mod 10^6.
- Pairing key = `HKDF(x25519 ‖ kemSecret, salt = H(T, ct), label)`.
- **Leave `ct` out of the digits.** The joiner picks it after seeing `nI`, so a device in the middle could
  grind ciphertexts until the digits matched. A swapped `ct` only gives the two devices different pairing
  keys, and their answers don't open.
- **Why a device in the middle wins only one time in a million:** on each leg the honest device's fresh
  randomness is fixed after the attacker's last choice. The first version had no commitment: an attacker saw
  the joiner's digits first, then tried a million keys in seconds.

**Confirming:**

- Each person taps "It matches" or "They're different" on each device within 3 minutes (plus 30 s grace
  while waiting for the other's answer). The answers go sealed under the pairing key.
- **K and the group record leave the inviter only after both yeses.** The joiner stores K only after its own
  yes, and only if the welcome arrived after it; an earlier one is rejected.
- A no, or silence, stops both, and nothing is kept. After a no, wait up to 2 s for the other's answer before
  hanging up: closing a socket with unread data resets it and loses the "no".

**Strays and limits:** 10 s per step on the local network, 45 s through the mailbox (polled every 2 s); at
most 4 connections at once; malformed frames, wrong codes, other versions and slow devices are strays, and 8
strays end the invite. A device that takes the nonce and leaves has used the invite up. Any other version is
told "Update on both devices and try again."

**Local and relay together:** both routes run at once, the first commitment that opens claims the invite
(compare-and-set), and the other stands down. The first sync runs on the same connection.

---

## 5 · One authenticated session

The same exchange runs on every direct transport.

- **Framing:** a 4-byte big-endian length, then the bytes; at most 16 MiB a frame.
- **Hello, in clear, at most 4 KiB:** `{v, transport, dayTag, nonce(16)}`. `dayTag = base32(HMAC(auth,
  lp(label) ‖ lp(transport) ‖ lp(UTC date)))[:16]`; yesterday's, today's and tomorrow's are accepted. No device
  id, group id or relay path. **The caller speaks first;** a listener says nothing until a hello with a valid
  tag arrives, so a scanner hears silence. (Where both sides open at once, as on a radio link, both send.)
- **Transcript:** the lower nonce is `lo`. `T = SHA-256(lp(label) ‖ lp(version) ‖ lp(transport) ‖ lp(groupId)
  ‖ lp(loHello) ‖ lp(hiHello))` over the exact bytes sent; `lp` is a 4-byte length prefix.
- **Mutual proof, in clear:** `HMAC(auth, lp(label) ‖ lp(side) ‖ lp(T))`, each side its own, compared in
  constant time.
- **Frame keys per direction:** `HKDF(auth, salt = T, "lo>hi")` and `"hi>lo"`; AES-256-GCM with nonce
  `0x00000000 ‖ counter(8)`, the counter never sent. An altered, dropped, replayed, reordered or spliced frame
  fails, and so does every frame after it.
- **Frames:**
  1. **Have** `{deviceId, marks: deviceId → contiguous, addresses, capabilities}`
  2. **Records:** still sealed under the data key, about 512 KiB or 200 records per frame
  3. **Done** `{count}`
  4. **Ack**

  Send and receive at the same time: two devices that each send a lot before reading deadlock on full
  buffers. A wrong count in Done is tampering. Each side sends Ack only after its own Done.
- **Success only after the peer's Done and its Ack.** Only then record what was delivered, update what the
  peer holds, store its addresses and say "synced".
- **Reflection:** keep your own nonces for one more deadline; a hello carrying one means you reached
  yourself. Refuse a Have with your own device id.
- **Caps and deadlines:** frames before the proof over 4 KiB are refused unread; hello and proof finish within
  10 s (local) or 20 s (radio), however slowly the bytes trickle; then 30 s of read silence or a 30 s stalled
  send ends it. A listener allows 3 connections awaiting proof (a new one pushes out the oldest) and 8 in all.
- **One self-started session at a time,** the lock taken only **after** the proof, waiting at most 10 s, then
  failing loudly. Incoming sessions don't take it, so two devices dialling each other can't deadlock.
- **Cancelling closes the channel at once** (blocked I/O never sees a cancellation). A cancel isn't a
  failure: the last result stands.

---

## 6 · Transports

All optional, layered, **local first, then remote.**

### Local network

- **Service discovery with a generic service type** (`_<generic>-sync._tcp`) that names nothing; the instance
  name is the day's tag.
- **Port** = `20000 + (HMAC(auth, label ‖ date) mod 12000)`, below the ephemeral range; a random one if taken.
  Dial today's, then yesterday's.
- **Each device sends its private addresses, sealed,** in every Have and every sync file; keep the last 6.
  Dial those on a network this device is on now first (1 s connect), and start discovery 0.25 s later. All
  of a peer's addresses at once, IPv4 first.
- **Never a hostname or public address, never a network sweep.** Fixed ports only in debug builds: a fixed
  port in a release marks the device on every network.

### A nearby radio link

For when there is no shared network. Started by hand on both devices.

- **A fixed, neutral service id** that doesn't name the app. Endpoint name = a group tag (10) and a device tag
  (6), both daily HMACs under the auth key. Accept only a peer carrying the group tag for yesterday, today or
  tomorrow: a filter, not authentication; the session proof (§5) is the authentication.
- **Tie-break:** the lower device tag connects. The other connects too after seeing the peer for 4 s, because
  discovery can work one way only; crossing requests resolve to one link.
- **The session runs with its own transport label,** so it can't be spliced into a local one.
- It runs beside a local look; the first to finish ends both. After 20 s, try the shared folder too; after
  60 s, say so and keep looking.

### A sealed sync file, sent by the person's messaging app

- **Bytes:** `0xFE ‖ version ‖ salt(16) ‖ AES-GCM(HKDF(auth, salt, label), gzip(JSON), AD = lp(label) ‖
  lp(header) ‖ lp(groupId))`. 0xFE never starts UTF-8 text, so it can't pass for a text share.
- **Contents:** sender, time made, its marks, the records the peer lacks by its last known marks, addresses,
  and the large items held whole. Nothing in clear.
- **Caps:** 64 MiB read, 256 MiB unpacked.
- **Receiving:** recognise it by the first byte, hold it in memory until the app is unlocked, then open it.
  A file that opens is imported without asking; one from this device is refused. **Replays are harmless:**
  held records are ignored and marks only move forward. Offer "send one back", since the sender can't know
  it arrived.

### A shared cloud folder

Picked by the person through the system's folder picker, so the app needs no cloud account of its own.

- **One writer per file:** each device writes only its own file and finds the others' by name, including
  any "(1)" copies.
- **Storage-provider quirks:** whole-file rewrites only; a new file can be invisible for about a second, so
  list, read, create and write retry at 100, 250, 500 and 1,000 ms (a refusal isn't retried); two files can
  share a name, so read every match and write the newest; listings can be stale, so ask for a refresh and
  re-list while the provider says it is still loading (at most 6 s), and never re-create a file missing from
  a listing that is still loading.
- **Rewrite your own file only** when its contents changed (ignoring time and addresses), the person tapped
  Sync now, or it is 50 minutes old, as a sign of life.
- **Isolate slow storage:** provider calls can hang for good. Run them one at a time in their own scope; a sync
  waits what's left of a 2-minute budget, then says so, and the call is abandoned after 3 minutes.
- **Fail loudly:** the folder moved, deleted or no longer allowed, or a device's own file found where
  another's should be.

### An optional ciphertext relay

A free hosted document database that stores only sealed records. The source dropped it for new groups; the
local network and the folder were enough, and it is the weakest point if K leaks (§3).

- **Record path** `groups/{blindGroup}/log/{blindDevice}_{seq, 12 digits}`; body `{d, s, a: 0, b: sealed,
  m: HMAC(auth, …)}`, with the time only inside the seal. (Length-prefix the MAC input in a new design.)
- **Security rules:** signed-in callers only, no listing; an exact field set, blobs at most 600 KB, fixed id
  formats; an update must be byte-identical (so retries work) and deletes are forbidden. Pairing mailbox
  fields are write-once, at most 20 KB, with an expiry under two hours removed by a TTL policy.
- **Pulls:** per known device, list after the highest seq held (pages of 300); fetch gaps by id; one full
  listing a day, resumable. A heartbeat record after 20 hours with nothing written.
- **A daily meter per device** (in the source, 20,000 reads and 8,000 writes, about 40% of the free quota).
  Past it, pause until tomorrow and say so.

### Order and the final word

- **Per-device switches** for local and remote; local can be off only while remote is on.
- **A round:** a quick local look, then the folder; on opening the app, both at once. Keep going for up to 2
  minutes (20 s looks, 2 s pauses, at least 10 s for the folder).
- **Only when nothing worked, one plain sentence** that says who does what: "Ask <device> to join the Wi-Fi
  and open the app", or "Your changes are in the shared folder; <device> hasn't used it yet." No exception
  text, addresses or error codes on screen.

---

## 7 · Large items

Photos, video and files. **Never in the log, never through the relay or the sync file.**

- **The log holds metadata only:** an "added" event (id, kind, size, SHA-256 of the sealed file) and a final
  "removed" event.
- **Each item has its own random 256-bit key,** sealed under the data key. Deleting the key shreds the item.
- **Sealed in segments:** `'A' ‖ version ‖ segmentSize(4) ‖ salt(16) ‖ segments`, 1 MiB each, every segment
  AES-GCM under `HKDF(itemKey, salt, label ‖ part)` with nonce `prefix(7) ‖ index(4) ‖ lastFlag(1)` and the
  group and item as associated data.

**In a direct session,** after both Acks, outside the session lock, and only when both Haves carry the
capability:

1. **ItemsHave** `{on, ids held whole}`
2. **ItemsWant** `{asks: [{id, from: bytes already held}]}`
3. **ItemPart** `{id, file, offset, total, data}`, 256 KiB each, for at most 8 s
4. **ItemsDone** `{count, more}`

- Key, previews and thumbnail first (each whole, at most 4 MiB), then the item, resumed from a partial file.
  Small kinds first, newest first; no video over the radio link.
- **Verify before placing:** the key opens, the previews open, the size and the SHA-256 match the record.
- A part nobody asked for ends the item phase, not the sync. **An item failure never fails the sync;**
  "more" brings the dialling device back a few seconds later.

**Through the shared folder:** one bundle file per item, `0xFD ‖ version ‖ id(u16 length) ‖ per file: name(u8
length), size(i64), bytes`. Each device's sync file lists what it holds whole, and each round plans:

- **leave** what a peer lacks (nothing until it has said what it holds);
- **take** what a peer left that this device lacks;
- **clear** your own bundles once every peer that should have them holds them, or the item was deleted.

A short own copy is rewritten; one still arriving waits a round. An item moved in a session is never also left
in the folder.

---

## 8 · When to sync, and what it says

- **On opening the app:** a folder round at once beside the local look, and the folder again at 10 and 20 s.
- **After a write:** a round 0.3 s later, then quiet looks while the app is open until the peers hold
  everything. The folder push waits 6 s after the first pending change, batching what follows.
- **While open:** a look every 30 s with nothing waiting, for a device that can be found but can't find.
  Keep looking while large items are owed either way, backing off to 60 s when nothing moved.
- **On leaving the app:** one background job.
- **A periodic background job, every 30 minutes,** skipped while the device is locked; the folder on every
  second run; up to 6 minutes for a large-item round.
- **When the network comes up** while the app is open: re-advertise after 1.5 s, and look.
- **A cancel is not a failure:** nothing is recorded, and the last result stands.
- **Say every outcome in words** (`product-ux.md` §8):
  - "Synced with <device>: received 3, sent 1."
  - "Found <device> but couldn't connect; the app may be closed there. It'll try again."
  - "This device was locked, so sync couldn't run. Unlock it; it'll try again."
  - "That sync file doesn't open with this group's keys."
  - "<device> hasn't synced in 3 days."

---

## 9 · More than two devices

The source ran with two. The design generalises; these are the places that change:

| Part | With two | With more |
|---|---|---|
| Marks (§2) | Per device already | The same, plus "what this peer holds" kept **per peer** |
| Sessions (§5) | One peer | Pairwise: one session per reachable peer, the lock per session |
| Adding a device (§4) | Between two devices | Any device in the group can invite; the new device gets the same K and group record |
| Shared folder (§6) | Two fixed writer slots | One file per device id |
| Large-item holds (§7) | One peer | Per peer; clear a bundle only when every peer that should get it holds it |
| Privacy between people | n/a | Optional, for groups of several people: one member's private records gated in the app. The key is shared, so this is a courtesy, not a protection (§3) |

---

## 10 · Testing

**Keep the crypto and the protocols in a module with no platform dependency,** with the platform's X25519 and
ML-KEM injected, and test them as plain unit tests:

- **The fold:** skewed clocks, a non-decreasing event clock, unparseable records kept, clashes reported.
- **Adding a device:** both yes delivers the key; either no stops both; the joiner never keeps K without its
  own yes; a device in the middle matches only by chance; a reveal that doesn't match its commit is refused;
  a swapped ML-KEM key changes the digits; a swapped ciphertext stops pairing; strays end the invite; other
  versions are told to update; mailbox fields are write-once; the relay loses to the local network.
- **The session:** the transcript binds version, transport, group and both hellos; frames open only in order
  and untouched; a relay that passes everything reads nothing; altered, dropped, reordered, replayed, forged
  or cut frames fail on both sides; **losing the very last frame never gives a false success;** a device
  spliced to itself is caught; big two-way exchanges don't deadlock; wrong group, key and version are
  refused; oversize frames before the proof are refused; slow peers are cut; a session on one transport
  can't be answered as another.
- **The sync file:** opens only with the key, carries only what the peer lacks, has nothing readable,
  fails loudly for another group or tampering.
- **Large items:** request order, resume, placement, mixed versions, timeouts, items that fail their check,
  unrequested parts, the bundle format, the folder plan.

**Discovery needs devices.** A scripted journey on two emulators (pairing by typed code, local sync
throughout, a damaged sync file refused, a folder with the local network off, an upgrade with mixed versions)
is the sync suite of a release (`parallel-development.md` §4). **A radio link passing between emulators proves little:** keep a
written checklist for two real devices (no shared network, a third party's group ignored, permissions
refused, the release build).

---

## 11 · Traps

Each one happened in the source and is fixed above.

1. **Pairing without commit-then-reveal** let a device in the middle grind a million keys in seconds (§4).
2. **The last frame lost looked like success,** until success needed both Done and Ack (§5).
3. **Sending and receiving in turn deadlocked** large two-way exchanges (§5).
4. **Taking the session lock before the proof,** or for incoming sessions, deadlocked two devices dialling
   each other (§5).
5. **A cancelled socket held the lock:** close the channel on cancel (§5).
6. **A radio stream announced itself only once bytes moved,** while each side waited for the other's
   stream before writing its hello. Start the session at once over an input that waits, and wait for "sent"
   before hanging up, or the last frames are lost.
7. **Overlapping radio runs:** an old run's cleanup stopped the new run's radios. Guard every callback with
   "latest run only".
8. **A service id or name that named the app** told anyone in range what was installed.
9. **The relay leaked event times** in a clear field. Times live only inside the seal.
10. **Storage providers can hang forever:** isolate their calls (§6).
11. **Sync errors once showed exception text and addresses.** Use a fixed set of sentences (§6, §8).
12. **A restored install reusing an old device id** collides with its own past slots: a fresh id on every
    join, restore and start-over (§2).

---

## 12 · Evidence

| Part | How far it was proven |
|---|---|
| Local-network sync, adding a device, the shared folder | Shipped across many releases and used daily on real devices. Real use drove the timings in §8: a change that took minutes with both devices on one network, a folder unused for hours, an item whose record arrived with nothing going to fetch it, a folder push and check that were too slow |
| A shared folder from another account | Proven on a real device: listed, read, created and rewritten |
| The nearby radio link | Two emulators only. No recorded result on real devices |
| The locked-device deferral | An emulator |
| Adding a device, the sync file, the folder with a local directory | Each release's scripted two-emulator journey |
| The ciphertext relay | Unit tests only; not offered to new groups |
| QR scanning | Real devices only, by the owner, at release |
| Per-device signatures, admission, re-keying | Design only |
| More than two devices (§9) | Generalisation; never run |
| How long a cloud folder takes to hand a change across | Not measured |
