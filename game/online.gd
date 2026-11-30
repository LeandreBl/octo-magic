extends Node
## Autoload `Online`: the player's account on the online server
## (backend/, NestJS). Firebase email/password or Google login through the
## Identity Toolkit REST API. Google: on web through the website's account
## page (web/site.js); native in the system browser, which comes back on a
## local port (GOOGLE_PORT). An account has several
## characters, each with its profile; once logged in, the profile is the
## active character's (picked or created on game/characters.gd): pulled at
## login, pushed on every save, forged .spell bundles (per account) with it.
## The forge (/api/forge) and the coop lobby (game/net.gd) use its token.
## Offline: the session (and its characters' names) is kept, the game plays
## on the local profile, merged with the server's once it answers (sync).
## Native builds play without an account too (can_play), on the local
## profile: merged into the account's character at the login.
##
## Server URL: OCTO_SERVER, else the page's origin on web, else
## octo/server_url in project.godot, else the production API. OCTO_AUTH_EMULATOR (host:port) logs in
## on the Firebase Auth emulator instead.

signal changed

const SESSION := "user://session.json"
const SYNCED := "user://synced.json"  # see _sync()
const ProfileState := preload("res://game/profile.gd")
const WEB_SESSION := "octo.session"  # localStorage key, shared with the website (web/site.js)
## The native Google login's redirect, http://localhost:GOOGLE_PORT/, is
## registered on the Google OAuth client: change both together.
const GOOGLE_PORT := 47815
const GOOGLE_PAGE := "<!doctype html><meta charset=utf-8><title>Octo Magic</title><p>Octo Magic: back to the game, you can close this tab."
const SPELL_ID := "^[\\w-]{1,64}$"
## Login errors, in English (translated where shown, locale/fr.po).
const ERRORS := {"EMAIL_EXISTS": "email already in use", "EMAIL_NOT_FOUND": "invalid credentials",
	"INVALID_PASSWORD": "invalid credentials", "INVALID_LOGIN_CREDENTIALS": "invalid credentials",
	"INVALID_EMAIL": "invalid email", "MISSING_PASSWORD": "missing password",
	"WEAK_PASSWORD": "password too short (6 characters min.)",
	"TOO_MANY_ATTEMPTS_TRY_LATER": "too many attempts, try again later", "USER_DISABLED": "account disabled",
	"INVALID_IDP_RESPONSE": "Google login cancelled or refused",
	"NEED_CONFIRMATION": "this email has a password account: log in with the password, Google will be linked to it"}

var server := ""
var identity := "https://identitytoolkit.googleapis.com/v1/accounts:"
var secure_token := "https://securetoken.googleapis.com/v1/token?key="
var api_key := ""  # Firebase web API key, from /api/config
var email := ""
var character := ""  # active character's id, kept in the session
var characters := []  # the account's [{id, name, spell, updatedAt}], from the last pull
var status := ""  # last news, for the account panel (English, translated there)
var _token := ""
var _refresh := ""
var _expires := 0.0  # unix time of _token's end
var _pulling := false  # applying the merged profile: its save is not a change
var _synced := false  # the active character's profile was synced once since launch or login
var _pushing := false
var _dirty := false
var _google: TCPServer  # the native Google login waiting for the browser
var _link := ""  # Google ID token to link to the account at the next password login


func _init() -> void:
	process_mode = PROCESS_MODE_ALWAYS  # menus pause the tree: its HTTPRequests must still poll


func _ready() -> void:
	server = OS.get_environment("OCTO_SERVER")
	if server.is_empty() and OS.has_feature("web"):
		server = str(JavaScriptBridge.eval("location.origin"))
	if server.is_empty():
		server = ProjectSettings.get_setting("octo/server_url", "https://octo-magic.api.notdotio.com")
	server = server.trim_suffix("/")
	var emulator := OS.get_environment("OCTO_AUTH_EMULATOR")
	if emulator:
		identity = "http://%s/identitytoolkit.googleapis.com/v1/accounts:" % emulator
		secure_token = "http://%s/securetoken.googleapis.com/v1/token?key=" % emulator
	Profile.saved.connect(_on_saved)
	var s: Variant = _load_session()
	if s is Dictionary and s.get("refresh", "") != "":
		email = str(s.get("email", ""))
		character = str(s.get("character", ""))
		characters = s.get("characters") if s.get("characters") is Array else []
		_refresh = str(s.refresh)
	# Until the server answered, the session is unchecked and the profile is the
	# local one: tried again (server down, a request timed out across a long
	# frame: hidden tab, loading) instead of staying logged in, every request failing.
	while logged_in() and not _synced:
		if not (await id_token()).is_empty():
			await pull()
		changed.emit()
		if not _synced:
			await get_tree().create_timer(5.0).timeout


## The active character's name, "" without one.
func character_name() -> String:
	for c in characters:
		if c is Dictionary and str(c.get("id")) == character:
			return str(c.get("name", ""))
	return ""


func logged_in() -> bool:
	return not _refresh.is_empty()


## A run may start: logged in with a character, or a guest on a native build
## (the mobile app plays without internet).
func can_play() -> bool:
	return not character.is_empty() if logged_in() else not OS.has_feature("web")


## Logs in (or creates the account), then syncs the profile. Returns an error
## message, or "".
func login(mail: String, password: String, create := false) -> String:
	if api_key.is_empty() and not await _config():
		return "server unreachable"
	var r := await _http(identity + ("signUp" if create else "signInWithPassword") + "?key=" + api_key,
		HTTPClient.METHOD_POST, {"email": mail.strip_edges(), "password": password, "returnSecureToken": true})
	if r.ok and _link:  # see login_google()
		var link := _link
		_link = ""
		var l := await _idp({"idToken": r.json.idToken, "postBody": "id_token=%s&providerId=google.com" % link,
			"requestUri": "http://localhost"})
		if l.ok:
			r = l
	return await _logged_in(r, mail)


## Logs in with Google: on web, the website's account page does it and comes
## back to the game; native, in the system browser, back on GOOGLE_PORT.
## Returns an error message, or "".
func login_google() -> String:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.top.location.assign('/account?google')")
		return ""
	if api_key.is_empty() and not await _config():
		return "server unreachable"
	var uri := "http://localhost:%d/" % GOOGLE_PORT
	var r := await _http(identity + "createAuthUri?key=" + api_key, HTTPClient.METHOD_POST,
		{"providerId": "google.com", "continueUri": uri, "authFlowType": "CODE_FLOW"})  # ?code=, a #fragment never reaches the port
	if not r.ok:
		return _error(r)
	if _google:
		_google.stop()  # a login left in the browser: this one replaces it
	var tcp := TCPServer.new()
	_google = tcp
	if tcp.listen(GOOGLE_PORT, "127.0.0.1") != OK:
		return "local port %d busy" % GOOGLE_PORT
	OS.shell_open(str(r.json.authUri))
	# ponytail: reads only the first chunk of each request, enough for its first line.
	var query := ""
	var peers: Array[StreamPeerTCP] = []
	var deadline := Time.get_ticks_msec() + 600000
	while query.is_empty() and tcp.is_listening() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if tcp.is_connection_available():
			peers.append(tcp.take_connection())
		for p in peers:
			p.poll()
			if p.get_status() != StreamPeerTCP.STATUS_CONNECTED or p.get_available_bytes() == 0:
				continue
			var path := p.get_utf8_string(p.get_available_bytes()).get_slice("\r\n", 0).get_slice(" ", 1)
			var back := path.begins_with("/?")  # GET /?state=…&code=… (a favicon gets an empty page)
			p.put_data(("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\n\r\n"
				+ (GOOGLE_PAGE if back else "")).to_utf8_buffer())
			p.disconnect_from_host()
			if back:
				query = path
	tcp.stop()
	if query.is_empty():
		return "Google login cancelled or refused"
	r = await _idp({"requestUri": uri + query.trim_prefix("/"), "sessionId": r.json.sessionId, "returnIdpCredential": true})
	if r.ok and r.json is Dictionary and r.json.get("needConfirmation", false):
		_link = str(r.json.get("oauthIdToken", ""))
		return ERRORS.NEED_CONFIRMATION
	return await _logged_in(r, "")


func _idp(body: Dictionary) -> Dictionary:
	body.returnSecureToken = true
	return await _http(identity + "signInWithIdp?key=" + api_key, HTTPClient.METHOD_POST, body)


## The end of a login: the session, then the profile. Returns an error message, or "".
func _logged_in(r: Dictionary, mail: String) -> String:
	if not r.ok:
		return _error(r)
	email = str(r.json.get("email", mail))
	_set_session(r.json.idToken, r.json.refreshToken, r.json.expiresIn)
	if not FileAccess.file_exists(SYNCED):  # the guest's progress, for the first character synced
		var fresh := ProfileState.new()  # the base: a guest's untouched choices are no change
		_store_synced("", fresh.to_dict())
		fresh.free()
	await pull()
	changed.emit()
	return ""


func _error(r: Dictionary) -> String:
	var e: Variant = r.json.get("error") if r.json is Dictionary else null
	var code := str(e.get("message", "")) if e is Dictionary else ""
	return ERRORS.get(code.get_slice(" ", 0), code if code else "identity server unreachable")


func logout() -> void:
	email = ""
	character = ""
	characters = []
	_token = ""
	_refresh = ""
	_synced = false
	status = ""
	# Everything on the server: the next guest starts fresh. Else the local
	# profile is kept for this character's next sync.
	# ponytail: a guest playing on it then logging in another account loses that play.
	var s: Variant = JSON.parse_string(FileAccess.get_file_as_string(SYNCED)) if FileAccess.file_exists(SYNCED) else null
	if s is Dictionary and s.get("profile") == ProfileState.norm(Profile.to_dict()):
		DirAccess.remove_absolute(SYNCED)
		_pulling = true
		Profile.apply({})
		Profile.save()
		_pulling = false
	if OS.has_feature("web"):
		JavaScriptBridge.eval("localStorage.removeItem('%s')" % WEB_SESSION)
	else:
		DirAccess.remove_absolute(SESSION)
	changed.emit()


## ["Authorization: Bearer <ID token>"]; [] when logged out.
func auth_headers() -> PackedStringArray:
	var token := await id_token()
	return PackedStringArray(["Authorization: Bearer " + token] if token else [])


## The Firebase ID token, refreshed when needed; "" when logged out or the
## session is gone.
func id_token() -> String:
	if not logged_in():
		return ""
	if api_key.is_empty() and not await _config():  # no key, Google refuses every refresh (403)
		return ""
	if _token.is_empty() or Time.get_unix_time_from_system() > _expires - 60.0:
		var r := await _http(secure_token + api_key, HTTPClient.METHOD_POST,
			"grant_type=refresh_token&refresh_token=" + _refresh.uri_encode(),
			["Content-Type: application/x-www-form-urlencoded"])
		if r.code == 400:  # revoked or expired: log in again
			logout()
			status = "Session expired, log in again."
		if not r.ok:
			return ""
		_set_session(r.json.id_token, r.json.refresh_token, r.json.expires_in)
	return _token


## GET/PUT on the server's /api, logged in. Body: a Dictionary (JSON) or bytes.
func api(path: String, method := HTTPClient.METHOD_GET, body: Variant = null) -> Dictionary:
	var headers := await auth_headers()
	if headers.is_empty():
		return {"ok": false, "code": 401, "body": PackedByteArray(), "json": null}
	return await _http(server + path, method, body, headers)


## Makes `id` the active character and loads its profile.
func select(id: String) -> void:
	if id != character and not character.is_empty():
		await sync()  # the current character's last changes, before its profile is left
	character = id
	_save_session()
	await pull()
	changed.emit()


## A new character with a fresh profile (its starting spell and look), made
## active. Returns an error message, or "".
func create_character(char_name: String, spell: String, look := {}) -> String:
	var r := await api("/api/characters", HTTPClient.METHOD_POST,
		{"name": char_name, "spell": spell, "profile": {"spells": {"primary": spell}, "look": look}})
	if not r.ok or not r.json is Dictionary:
		var e: Variant = r.json.get("error") if r.json is Dictionary else null
		return str(e) if e else "server unreachable"
	await select(str(r.json.id))
	return ""


## Renames character `id`. Returns an error message, or "".
func rename_character(id: String, char_name: String) -> String:
	var r := await api("/api/characters/%s" % id.uri_encode(), HTTPClient.METHOD_PATCH, {"name": char_name})
	if not r.ok:
		var e: Variant = r.json.get("error") if r.json is Dictionary else null
		return str(e) if e else "server unreachable"
	for c in characters:
		if c is Dictionary and str(c.get("id")) == id:
			c.name = char_name
	return ""


## Deletes character `id` and its profile. The active one: none is left
## active (Online.changed), the player picks another or creates one.
## Returns an error message, or "".
func delete_character(id: String) -> String:
	var r := await api("/api/characters/%s" % id.uri_encode(), HTTPClient.METHOD_DELETE)
	if not r.ok and r.code != 404:
		var e: Variant = r.json.get("error") if r.json is Dictionary else null
		return str(e) if e else "server unreachable"
	characters = characters.filter(func(c): return not (c is Dictionary and str(c.get("id")) == id))
	if id == character:
		character = ""
		_save_session()
		changed.emit()
	return ""


## The account's characters, then the active one's profile synced (sync;
## no saved active character: the first one; no character: none,
## game/characters.gd creates one).
func pull() -> void:
	_synced = false
	var l := await api("/api/characters")
	if not l.ok or not l.json is Array:
		status = "Profile not synced (server unreachable)."
		return
	characters = l.json
	if characters.is_empty():
		character = ""
	elif not characters.any(func(c): return c is Dictionary and str(c.get("id")) == character):
		character = str(characters[0].id)
	_save_session()  # with the names, for offline
	if character.is_empty():
		status = ""
		_synced = true
		return
	await sync()


## A forged spell's bundle, to the server (the profile follows on its save).
func push_spell(id: String, path: String) -> void:
	if logged_in():
		api("/api/spells/" + id, HTTPClient.METHOD_PUT, FileAccess.get_file_as_bytes(path))


func _on_saved() -> void:
	if logged_in() and not _pulling and not character.is_empty():
		sync()


## The local and the server's profile merged both ways (Profile.merge), one
## sync at a time: a save meanwhile syncs again after it. Offline, it fails
## and the next save, launch or login tries again: nothing is lost.
func sync() -> void:
	_dirty = true
	if _pushing:
		while _pushing:
			await get_tree().process_frame
		return
	_pushing = true
	while _dirty:
		_dirty = false
		var ok := await _sync()
		status = "Profile synced." if ok else "Profile not synced (server unreachable)."
		_synced = _synced or ok
	_pushing = false


## SYNCED holds {character, profile}: the last copy both sides agreed on,
## the merge's base. character "": the local profile is a guest's progress,
## merged into the first character synced.
func _sync() -> bool:
	var id := character
	var r := await api("/api/characters/%s/profile" % id.uri_encode())
	if not r.ok or not r.json is Dictionary:
		return false
	var remote: Dictionary = r.json
	var s: Variant = JSON.parse_string(FileAccess.get_file_as_string(SYNCED)) if FileAccess.file_exists(SYNCED) else null
	var base: Variant = s.get("profile") if s is Dictionary and str(s.get("character")) in [id, ""] else null
	# The server's forged spells' bundles not here yet (merging: the local ones are this character's).
	var known: Array = Profile.forged.map(func(f): return f.id) if base is Dictionary else []
	DirAccess.make_dir_recursive_absolute("user://spells")
	for f in remote.get("forged") if remote.get("forged") is Array else []:
		if not f is Dictionary or not RegEx.create_from_string(SPELL_ID).search(str(f.get("id"))):
			continue
		f.file = "user://spells/%s.spell" % f.id  # never a path from the server
		if f.id in known:
			continue
		var b := await api("/api/spells/" + f.id)
		if b.ok and b.body.slice(0, 2).get_string_from_ascii() == "PK":
			var file := FileAccess.open(f.file, FileAccess.WRITE)
			file.store_buffer(b.body)
			file.close()
		else:
			DirAccess.remove_absolute(f.file)  # the spell falls back to its JSON, without art
	if id != character:  # switched meanwhile
		return false
	# No base: the local profile is another character's (or from before SYNCED): the server's wins.
	var merged := ProfileState.merge(base, Profile.to_dict(), remote) if base is Dictionary else remote
	_pulling = true
	Profile.apply(merged)
	Profile.save()
	_pulling = false
	merged = ProfileState.norm(Profile.to_dict())
	remote = ProfileState.norm(remote)
	_store_synced(id, remote)  # the server's part is in: a failed PUT must not count it twice
	if merged != remote:
		var w := await api("/api/characters/%s/profile" % id.uri_encode(), HTTPClient.METHOD_PUT, merged)
		if not w.ok:
			return false
		_store_synced(id, merged)
	return true


func _store_synced(id: String, profile: Dictionary) -> void:
	FileAccess.open(SYNCED, FileAccess.WRITE).store_string(JSON.stringify({"character": id, "profile": profile}))


func _config() -> bool:
	var r := await _http(server + "/api/config")
	if not r.ok or not r.json is Dictionary:
		return false
	api_key = str(r.json.get("firebaseApiKey", ""))
	changed.emit()
	return not api_key.is_empty()


func _set_session(token: String, refresh: String, expires_in: Variant) -> void:
	_token = token
	_refresh = refresh
	_expires = Time.get_unix_time_from_system() + float(expires_in)
	_save_session()


func _save_session() -> void:
	var s := JSON.stringify({"email": email, "refresh": _refresh, "character": character,
		"characters": characters})
	if OS.has_feature("web"):  # JSON of a string is a JS string literal
		JavaScriptBridge.eval("localStorage.setItem('%s', %s)" % [WEB_SESSION, JSON.stringify(s)])
	else:
		FileAccess.open(SESSION, FileAccess.WRITE).store_string(s)


## {email, refresh, character, characters} of the last login, or null. On web, the website's: logged
## in on the site, logged in in the game.
func _load_session() -> Variant:
	var text := ""
	if OS.has_feature("web"):
		text = str(JavaScriptBridge.eval("localStorage.getItem('%s') || 'null'" % WEB_SESSION))
	elif FileAccess.file_exists(SESSION):
		text = FileAccess.get_file_as_string(SESSION)
	return JSON.parse_string(text) if text else null


## One request: {ok (2xx), code, body, json (or null)}.
func _http(url: String, method := HTTPClient.METHOD_GET, body: Variant = null, headers := PackedStringArray()) -> Dictionary:
	var req := HTTPRequest.new()
	req.timeout = 20.0
	# On web the browser's fetch already inflates gzip bodies but keeps the
	# Content-Encoding header: Godot would inflate them again and fail (the
	# Google token refresh, so every logged-in request).
	req.accept_gzip = not OS.has_feature("web")
	add_child(req)
	var err: int
	if body is PackedByteArray:
		err = req.request_raw(url, headers + PackedStringArray(["Content-Type: application/octet-stream"]), method, body)
	elif body is Dictionary:
		err = req.request(url, headers + PackedStringArray(["Content-Type: application/json"]), method, JSON.stringify(body))
	else:
		err = req.request(url, headers, method, str(body) if body != null else "")
	var r: Array = [HTTPRequest.RESULT_CANT_CONNECT, 0, [], PackedByteArray()]
	if err == OK:
		r = await req.request_completed
	req.queue_free()
	var json := JSON.new()
	var parsed: Variant = json.data if json.parse(r[3].get_string_from_utf8()) == OK else null
	return {"ok": r[0] == HTTPRequest.RESULT_SUCCESS and r[1] >= 200 and r[1] < 300, "code": r[1], "body": r[3], "json": parsed}
