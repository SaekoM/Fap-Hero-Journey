class_name JourneySeal
extends RefCounted

## The sealed lock: a locked journey's data is kept compressed and encrypted, not as plain JSON.
##
## There is no flag to flip: being sealed is the lock. A sealed journey.json holds an envelope,
##   {"Sealed": 1, "Data": "<base64>"}
## and nothing else. Scripts and video stay ordinary files. See RENDITIONS_DESIGN.md section 4.4.
##
## What it is for: nobody edits a locked journey in a text editor, and a sealed file that was altered is
## refused. What it is not: the key is built into an open-source app, so anyone willing to write a
## decoder can unseal a journey. It deters; it does not prevent.
##
## Journey data read from a sealed file carries two marks in memory, never on disk as plain text:
## "Locked": true (every existing lock gate reads it) and "Sealed": true (so writing the data back seals
## it again). Every reader and writer of a journey.json goes through data_from_text / text_for_file.
##
## The author's optional password is kept INSIDE the sealed data as a salted hash. It lets the builder
## turn a sealed copy back into an ordinary journey. It adds no secrecy: the data can be decoded without
## it, as it must be for a player to play the journey.

# The envelope, as it is on disk.
const ENVELOPE_MARK: String = "Sealed"
const ENVELOPE_DATA: String = "Data"
const ENVELOPE_VERSION: int = 1

# The marks on journey data read from a sealed file (see the class comment).
const LOCKED_MARK: String = "Locked"
const SEALED_MARK: String = "Sealed"
# The author's password record, {Salt, Hash, Rounds}, kept inside the sealed data.
const PASSWORD_KEY: String = "SealPassword"

# The first build that reads a sealed journey.
const MIN_APP_VERSION: String = "0.9.4"

# Both keys are derived from this. Changing it makes every sealed journey unreadable.
const APP_SECRET: String = "fhj-sealed-journey-7f3a9c41e2d85b06-do-not-change"
const MAC_PREFIX: String = "FHJSEAL1"
const AES_BLOCK_BYTES: int = 16
const MAC_BYTES: int = 32
const SIZE_HEADER_BYTES: int = 4
# Journey data larger than this is not a journey; refusing it keeps a damaged size from asking for the
# memory.
const LARGEST_JOURNEY_BYTES: int = 256 * 1024 * 1024

const PASSWORD_ROUNDS: int = 20000
const PASSWORD_SALT_BYTES: int = 16
const MOST_PASSWORD_ROUNDS: int = 1000000

# ── Journey data in memory ───────────────────────────────────────────────────


static func is_sealed(journey_data: Dictionary) -> bool:
	return bool(journey_data.get(SEALED_MARK, false))


# Marks journey data, in place, to be written sealed. `password_record` is from password_record(), or {}
# for a journey nobody can unlock.
static func mark_sealed(journey_data: Dictionary, password_record: Dictionary = {}) -> void:
	journey_data[LOCKED_MARK] = true
	journey_data[SEALED_MARK] = true
	if password_record.is_empty():
		journey_data.erase(PASSWORD_KEY)
	else:
		journey_data[PASSWORD_KEY] = password_record


# The journey data as an ordinary, editable journey: a copy with no lock, seal or password.
static func unlocked(journey_data: Dictionary) -> Dictionary:
	var plain: Dictionary = journey_data.duplicate(true)
	plain.erase(LOCKED_MARK)
	plain.erase(SEALED_MARK)
	plain.erase(PASSWORD_KEY)
	return plain


static func password_record_of(journey_data: Dictionary) -> Dictionary:
	var record: Variant = journey_data.get(PASSWORD_KEY, {})
	return record if record is Dictionary else {}


# Whether a sealed journey can be unlocked at all: its author set a password.
static func has_password(journey_data: Dictionary) -> bool:
	return is_sealed(journey_data) and not password_record_of(journey_data).is_empty()


# ── Reading and writing a journey.json ───────────────────────────────────────


# The text to write to a journey.json: the envelope for data marked sealed, plain JSON otherwise.
# "" when the data could not be turned into text; a caller must not write that.
static func text_for_file(journey_data: Dictionary) -> String:
	if not is_sealed(journey_data):
		return JSON.stringify(journey_data, "\t")
	# The marks are implied by the envelope, so they are not stored inside it.
	var inside: Dictionary = journey_data.duplicate()
	inside.erase(LOCKED_MARK)
	inside.erase(SEALED_MARK)
	var sealed: PackedByteArray = seal_bytes(JSON.stringify(inside).to_utf8_buffer())
	if sealed.is_empty():
		return ""
	return JSON.stringify(
		{ENVELOPE_MARK: ENVELOPE_VERSION, ENVELOPE_DATA: Marshalls.raw_to_base64(sealed)}
	)


# Reads a journey.json's text: {data, broken}. `data` is {} for text that is not a journey. `broken` is
# true when the text is a sealed journey that was altered or damaged: it is refused, never half-read.
static func data_from_text(text: String) -> Dictionary:
	var parser: JSON = JSON.new()
	if parser.parse(text) != OK or not (parser.data is Dictionary):
		return {"data": {}, "broken": false}
	var on_disk: Dictionary = parser.data
	if not is_envelope(on_disk):
		# A plain file cannot make itself sealed or carry a password: only an envelope does.
		on_disk.erase(SEALED_MARK)
		on_disk.erase(PASSWORD_KEY)
		return {"data": on_disk, "broken": false}
	var opened: PackedByteArray = open_bytes(Marshalls.base64_to_raw(str(on_disk[ENVELOPE_DATA])))
	if opened.is_empty() or parser.parse(opened.get_string_from_utf8()) != OK:
		return {"data": {}, "broken": true}
	if not (parser.data is Dictionary):
		return {"data": {}, "broken": true}
	var journey_data: Dictionary = parser.data
	journey_data[LOCKED_MARK] = true
	journey_data[SEALED_MARK] = true
	return {"data": journey_data, "broken": false}


# Whether a parsed journey.json is the envelope of a sealed journey.
static func is_envelope(on_disk: Dictionary) -> bool:
	return on_disk.has(ENVELOPE_MARK) and on_disk.get(ENVELOPE_DATA) is String


# Reads the journey.json at `path`: {data, broken}, as data_from_text. A missing file is {} and not
# broken.
static func read_file(path: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"data": {}, "broken": false}
	var text: String = file.get_as_text()
	file.close()
	return data_from_text(text)


# Writes journey data to the journey.json at `path`, sealed when it is marked sealed. The text is made
# before the file is opened, so a failure to make it never leaves the file empty. False when not written.
static func write_file(path: String, journey_data: Dictionary) -> bool:
	var text: String = text_for_file(journey_data)
	if text == "":
		return false
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	return true


# ── Unlocking with the author's password ─────────────────────────────────────

const UNLOCKED: String = ""
const REFUSED_NOT_SEALED: String = "not_sealed"
const REFUSED_NO_PASSWORD: String = "no_password"
const REFUSED_WRONG_PASSWORD: String = "wrong_password"
const REFUSED_NOT_WRITTEN: String = "not_written"


# Turns the sealed journey.json at `path` back into an ordinary editable one, given its author's
# password. Returns UNLOCKED or the reason it was refused; a refused file is left as it was.
static func unlock_file(path: String, password: String) -> String:
	var journey_data: Dictionary = read_file(path)["data"]
	if not is_sealed(journey_data):
		return REFUSED_NOT_SEALED
	if not has_password(journey_data):
		return REFUSED_NO_PASSWORD
	if not password_matches(password_record_of(journey_data), password):
		return REFUSED_WRONG_PASSWORD
	return UNLOCKED if write_file(path, unlocked(journey_data)) else REFUSED_NOT_WRITTEN


# ── The password ─────────────────────────────────────────────────────────────


# The record kept for a password: {Salt, Hash, Rounds}, never the password. {} for no password.
static func password_record(password: String) -> Dictionary:
	if password == "":
		return {}
	var salt: PackedByteArray = Crypto.new().generate_random_bytes(PASSWORD_SALT_BYTES)
	return {
		"Salt": salt.hex_encode(),
		"Hash": stretched_hash(password, salt, PASSWORD_ROUNDS).hex_encode(),
		"Rounds": PASSWORD_ROUNDS,
	}


static func password_matches(record: Dictionary, password: String) -> bool:
	var salt: PackedByteArray = str(record.get("Salt", "")).hex_decode()
	var expected: PackedByteArray = str(record.get("Hash", "")).hex_decode()
	var rounds: int = int(record.get("Rounds", 0))
	if password == "" or salt.is_empty() or expected.size() != MAC_BYTES:
		return false
	# The count is read from the file; one far beyond what this app writes would only freeze the app.
	if rounds < 1 or rounds > MOST_PASSWORD_ROUNDS:
		return false
	return Crypto.new().constant_time_compare(expected, stretched_hash(password, salt, rounds))


# PBKDF2 with HMAC-SHA256, one 32-byte block: many rounds, so guessing a password from its record is slow.
static func stretched_hash(password: String, salt: PackedByteArray, rounds: int) -> PackedByteArray:
	var crypto: Crypto = Crypto.new()
	var key: PackedByteArray = password.to_utf8_buffer()
	var first_block: PackedByteArray = salt.duplicate()
	first_block.append_array(PackedByteArray([0, 0, 0, 1]))
	var round_hash: PackedByteArray = crypto.hmac_digest(
		HashingContext.HASH_SHA256, key, first_block
	)
	# The result is every round's hash XORed together, held as four 64-bit words.
	var words: Array[int] = [0, 0, 0, 0]
	for word: int in 4:
		words[word] = round_hash.decode_s64(word * 8)
	for _round: int in range(1, rounds):
		round_hash = crypto.hmac_digest(HashingContext.HASH_SHA256, key, round_hash)
		for word: int in 4:
			words[word] ^= round_hash.decode_s64(word * 8)
	var result: PackedByteArray = PackedByteArray()
	result.resize(MAC_BYTES)
	for word: int in 4:
		result.encode_s64(word * 8, words[word])
	return result


# ── Sealing bytes ────────────────────────────────────────────────────────────
#
# Sealed bytes are  [iv 16][ciphertext][mac 32].  The ciphertext is AES-256-CBC of
# [size u32][the bytes, deflated], padded to whole blocks. The mac is HMAC-SHA256 over a fixed prefix,
# the iv and the ciphertext, checked before anything is decrypted.


# Seals `plain`. Empty when it could not be sealed.
static func seal_bytes(plain: PackedByteArray) -> PackedByteArray:
	if plain.is_empty() or plain.size() > LARGEST_JOURNEY_BYTES:
		return PackedByteArray()
	var packed: PackedByteArray = PackedByteArray()
	packed.resize(SIZE_HEADER_BYTES)
	packed.encode_u32(0, plain.size())
	packed.append_array(plain.compress(FileAccess.COMPRESSION_DEFLATE))
	# Padding says how long it is in every one of its bytes; a whole block when the size already fits.
	var padding: int = AES_BLOCK_BYTES - packed.size() % AES_BLOCK_BYTES
	for _byte: int in padding:
		packed.append(padding)

	var iv: PackedByteArray = Crypto.new().generate_random_bytes(AES_BLOCK_BYTES)
	var cipher: AESContext = AESContext.new()
	if cipher.start(AESContext.MODE_CBC_ENCRYPT, _key_for("encrypt"), iv) != OK:
		return PackedByteArray()
	var ciphertext: PackedByteArray = cipher.update(packed)
	cipher.finish()
	if ciphertext.size() != packed.size():
		return PackedByteArray()

	var sealed: PackedByteArray = iv.duplicate()
	sealed.append_array(ciphertext)
	sealed.append_array(_mac_of(iv, ciphertext))
	return sealed


# Opens bytes sealed by seal_bytes. Empty when they were altered, damaged or are not sealed bytes.
static func open_bytes(sealed: PackedByteArray) -> PackedByteArray:
	var nothing: PackedByteArray = PackedByteArray()
	var ciphertext_bytes: int = sealed.size() - AES_BLOCK_BYTES - MAC_BYTES
	if ciphertext_bytes < AES_BLOCK_BYTES or ciphertext_bytes % AES_BLOCK_BYTES != 0:
		return nothing
	var iv: PackedByteArray = sealed.slice(0, AES_BLOCK_BYTES)
	var ciphertext: PackedByteArray = sealed.slice(
		AES_BLOCK_BYTES, AES_BLOCK_BYTES + ciphertext_bytes
	)
	var mac: PackedByteArray = sealed.slice(AES_BLOCK_BYTES + ciphertext_bytes)
	if not Crypto.new().constant_time_compare(_mac_of(iv, ciphertext), mac):
		return nothing

	var cipher: AESContext = AESContext.new()
	if cipher.start(AESContext.MODE_CBC_DECRYPT, _key_for("encrypt"), iv) != OK:
		return nothing
	var packed: PackedByteArray = cipher.update(ciphertext)
	cipher.finish()

	var padding: int = packed[packed.size() - 1]
	if padding < 1 or padding > AES_BLOCK_BYTES or padding > packed.size() - SIZE_HEADER_BYTES:
		return nothing
	var plain_bytes: int = packed.decode_u32(0)
	if plain_bytes < 1 or plain_bytes > LARGEST_JOURNEY_BYTES:
		return nothing
	var plain: PackedByteArray = (
		packed
		. slice(SIZE_HEADER_BYTES, packed.size() - padding)
		. decompress(plain_bytes, FileAccess.COMPRESSION_DEFLATE)
	)
	return plain if plain.size() == plain_bytes else nothing


static func _mac_of(iv: PackedByteArray, ciphertext: PackedByteArray) -> PackedByteArray:
	var message: PackedByteArray = MAC_PREFIX.to_utf8_buffer()
	message.append_array(iv)
	message.append_array(ciphertext)
	return Crypto.new().hmac_digest(HashingContext.HASH_SHA256, _key_for("verify"), message)


# A 32-byte key for one purpose, so the encryption key and the mac key are never the same bytes.
static func _key_for(purpose: String) -> PackedByteArray:
	return (APP_SECRET + ":" + purpose).sha256_buffer()


# ── A sealed package ─────────────────────────────────────────────────────────


# The MinVersion a sealed package carries: the journey's own, or the first build that reads a seal when
# that is newer.
static func min_version_for_sealed(journey_min_version: String) -> String:
	return (
		journey_min_version
		if is_version_newer(journey_min_version, MIN_APP_VERSION)
		else MIN_APP_VERSION
	)


# Dotted numeric compare: true when `version` is strictly newer than `other`. Missing parts count as 0.
static func is_version_newer(version: String, other: String) -> bool:
	var parts: PackedStringArray = version.strip_edges().trim_prefix("v").split(".")
	var other_parts: PackedStringArray = other.strip_edges().trim_prefix("v").split(".")
	for index: int in maxi(parts.size(), other_parts.size()):
		var part: int = int(parts[index]) if index < parts.size() else 0
		var other_part: int = int(other_parts[index]) if index < other_parts.size() else 0
		if part != other_part:
			return part > other_part
	return false
