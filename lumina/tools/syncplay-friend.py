"""A minimal Syncplay-over-WebSocket client: joins a Plex Watch Together room as a second
device of the same account, prints what the room says, and pauses / plays / seeks on cue.
Usage: fakefriend.py HOST PORT ROOM_ID ACCOUNT_ID  (script of actions: see ACTIONS)"""
import base64, json, os, socket, ssl, struct, sys, time

host, port, room, uid = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]
me = json.dumps({"deviceIdentifier": "fakefriend-test", "deviceName": "Test friend", "userID": uid})
# (seconds after the first State, action)
ACTIONS = [(70, "leave")]

def connect():
    raw = socket.create_connection((host, port), 30)
    s = ssl.create_default_context().wrap_socket(raw, server_hostname=host)
    key = base64.b64encode(os.urandom(16)).decode()
    s.sendall(("GET /ws HTTP/1.1\r\nHost: %s:%d\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
               "Sec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n" % (host, port, key)).encode())
    hdr = b""
    while b"\r\n\r\n" not in hdr:
        hdr += s.recv(1)
    assert b" 101 " in hdr.split(b"\r\n")[0], hdr
    return s

TRACE = [0]
def send(s, obj):
    data = json.dumps(obj).encode()
    if TRACE[0] > 0:
        print(">>", data.decode()[:300]); TRACE[0] -= 1
    mask = os.urandom(4)
    n = len(data)
    head = bytes([0x81]) + (bytes([0x80 | n]) if n < 126 else bytes([0x80 | 126]) + struct.pack(">H", n))
    s.sendall(head + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(data)))

buf = b""
def frame():
    """one whole frame from buf: (opcode, payload), or None if more bytes are needed"""
    global buf
    if len(buf) < 2:
        return None
    op, n, off = buf[0] & 0x0f, buf[1] & 0x7f, 2
    if n == 126:
        if len(buf) < 4: return None
        n, off = struct.unpack(">H", buf[2:4])[0], 4
    elif n == 127:
        if len(buf) < 10: return None
        n, off = struct.unpack(">Q", buf[2:10])[0], 10
    if len(buf) < off + n:
        return None
    payload, buf = buf[off:off + n], buf[off + n:]
    return op, payload

def recv(s):
    global buf
    while True:
        f = frame()
        if f:
            op, payload = f
            if op == 1: return payload.decode()
            if op == 8: return None
            if op == 9:                       # ping: pong back (masked, as a client must)
                mask = os.urandom(4)
                s.sendall(bytes([0x8A, 0x80 | len(payload)]) + mask + bytes(c ^ mask[i % 4] for i, c in enumerate(payload)))
                print("(pong)")
            continue
        chunk = s.recv(65536)
        if not chunk: return None
        buf += chunk

s = connect()
send(s, {"Hello": {"room": {"name": room}, "username": me, "version": "1.6.4"}})
start = None; paused = True; pos = 0.0; last = time.time(); pending = None; ign = 0; done = set()
s.settimeout(5)
while True:
    try:
        line = recv(s)
    except socket.timeout:
        continue
    if line is None:
        print("closed"); break
    for part in line.split("\n"):
        if not part.strip(): continue
        m = json.loads(part)
        pass
        if "Hello" in m:
            print("hello ok"); send(s, {"List": {}})
        elif "List" in m:
            print("list:", [json.loads(k.rstrip("_")).get("deviceName") for k in (m["List"].get(room) or {})])
        elif "Set" in m:
            print("set:", json.dumps(m["Set"])[:160])
        elif "State" in m:
            st = m["State"]; ps = st["playstate"]; now = time.time()
            if not paused: pos += now - last
            last = now
            if start is None:
                start = now; pos = ps["position"]; paused = ps["paused"]
                send(s, {"Set": {"file": {"name": json.dumps({"ads": {"playing": False}, "uri": "test"})}}})
                send(s, {"Set": {"ready": {"isReady": True}}})
            by = ps.get("setBy")
            byname = json.loads(by.rstrip("_")).get("deviceName") if by else None
            ig = (st.get("ignoringOnTheFly") or {})
            if ig.get("client") == ign: ign = 0
            if byname and byname != "Test friend" and ign == 0 and (ps["paused"] != paused or ps.get("doSeek")):
                print("t=%3.0f  room: %s by %s at %.1f%s" % (now - start, "paused" if ps["paused"] else "playing", byname, ps["position"], " (seek)" if ps.get("doSeek") else ""))
                paused = ps["paused"]; pos = ps["position"]
            act = None
            for at, a in ACTIONS:
                if now - start >= at and a not in done:
                    done.add(a); act = a; break
            if act == "leave":
                print("t=%3.0f  leaving" % (now - start)); s.close(); sys.exit(0)
            doseek = False
            if act == "pause": paused = True; ign += 1; TRACE[0] = 0
            elif act == "play": paused = False; ign += 1
            elif act and act.startswith("seek"): pos += float(act[5:]); doseek = True; ign += 1
            if act: print("t=%3.0f  we %s (pos %.1f)" % (now - start, act, pos))
            send(s, {"State": {"ping": {"clientLatencyCalculation": now, "clientRtt": 0, "serverRtt": st["ping"].get("serverRtt", 0),
                                        "latencyCalculation": st["ping"].get("latencyCalculation", 0)},
                               "playstate": {"doSeek": doseek, "paused": paused, "position": pos, "setBy": None},
                               "ignoringOnTheFly": {"client": ign, "server": 0}}})
