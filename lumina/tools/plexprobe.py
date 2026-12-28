#!/opt/local/bin/python2.7
# Lumina slice 0 dev tool (runs on the quad, Python 2.7): asks Plex Media Server's
# universal video transcoder for a stream and reports what it decided, or saves a
# stretch of the stream as an MPEG-TS file for the decode benchmark.
#
#   plexprobe.py find                         candidate test titles (key, codecs, title)
#   plexprobe.py decide KEY [opts]            the server's decision for these limits
#   plexprobe.py fetch KEY OUT.ts [opts]      save SECONDS of the transcode to OUT.ts
#   plexprobe.py original KEY OUT MB          the original file's first MB megabytes
#                                             (direct-play clips: AVI/MPEG need no index)
#
# opts: --limit 'type=upperBound&name=video.level&value=31' (repeatable)
#       --res 1280x720 --kbps 4000 --vcodec h264 --acodec aac --container mpegts
#       --offset SEC --seconds SEC --direct (allow direct stream) --subs STREAMID (burn in)
#
# Reads the server URL and token from ~/.config/ppc/sonora/{server,server-token} (dev
# only; Lumina signs in for itself in slice 1). Never prints the token.
import os, sys, time, urllib, urllib2, uuid, re
import xml.etree.ElementTree as ET

CONF = os.path.expanduser('~/.config/ppc/sonora')
LCONF = os.path.expanduser('~/.config/ppc/lumina')
SERVER = open(os.path.join(CONF, 'server')).read().split()[0].rstrip('/')
TOKEN = open(os.path.join(CONF, 'server-token')).read().strip()

def client_id():
    p = os.path.join(LCONF, 'client-id')
    if not os.path.exists(p):
        if not os.path.isdir(LCONF):
            os.makedirs(LCONF)
        open(p, 'w').write('lumina-dev-' + str(uuid.uuid4()))
    return open(p).read().strip()

def headers(extra=None):
    h = {'X-Plex-Token': TOKEN, 'X-Plex-Client-Identifier': client_id(),
         'X-Plex-Product': 'Lumina', 'X-Plex-Version': '0.0.1', 'X-Plex-Platform': 'Generic',
         'X-Plex-Platform-Version': '10.5', 'X-Plex-Device': 'Power Mac',
         'X-Plex-Device-Name': 'Lumina dev (quad)', 'Accept': 'application/xml'}
    if extra:
        h['X-Plex-Client-Profile-Extra'] = extra
    return h

def get(path, extra=None, raw=False, timeout=120):
    url = path if path.startswith('http') else SERVER + path
    req = urllib2.Request(url, headers=headers(extra))
    try:
        data = urllib2.urlopen(req, timeout=timeout).read()
    except urllib2.HTTPError, e:
        msg = e.read()[:300]
        raise SystemExit('HTTP %d for %s: %s' % (e.code, path.split('?')[0], msg))
    return data if raw else ET.fromstring(data)

def profile_extra(o):
    proto = 'hls' if o['container'] == 'mpegts' else 'http'
    return ('add-transcode-target(type=videoProfile&context=streaming&protocol=%s&container=%s'
            '&videoCodec=%s&audioCodec=%s)'
            '+add-transcode-target-audio-codec(type=videoProfile&context=streaming&protocol=%s&audioCodec=%s)'
            '+add-limitation(scope=videoAudioCodec&scopeName=*&type=upperBound&name=audio.channels&value=2)'
            % (proto, o['container'], o['vcodec'], o['acodec'], proto, o['acodec'])
            + ''.join('+add-limitation(scope=videoCodec&scopeName=%s&%s)' % (o['vcodec'], l)
                      for l in o['limit']))

def params(key, o, session):
    p = [('path', '/library/metadata/%s' % key), ('mediaIndex', '0'), ('partIndex', '0'),
         ('protocol', 'hls' if o['container'] == 'mpegts' else 'http'),
         ('fastSeek', '1'), ('directPlay', '0'),
         ('directStream', '1' if o['direct'] else '0'), ('directStreamAudio', '0'),
         ('videoQuality', '100'), ('videoResolution', o['res']),
         ('maxVideoBitrate', str(o['kbps'])), ('audioBoost', '100'), ('location', 'lan'),
         ('offset', str(o['offset'])), ('session', session), ('hasMDE', '1'),
         ('autoAdjustQuality', '0'), ('copyts', '1')]
    if o['subs']:
        p += [('subtitleStreamID', o['subs']), ('subtitles', 'burn')]
    return urllib.urlencode(p)

def opts(args):
    o = {'res': '1280x720', 'kbps': 4000, 'vcodec': 'h264', 'acodec': 'aac', 'container': 'mpegts',
         'offset': 600, 'seconds': 60, 'direct': False, 'subs': None, 'limit': []}
    i = 0
    while i < len(args):
        a = args[i]
        if a == '--direct':
            o['direct'] = True; i += 1; continue
        k = a.lstrip('-')
        v = args[i + 1]
        if k == 'limit':        # e.g. type=match&name=video.profile&list=baseline
            o['limit'].append(v); i += 2; continue
        o[k] = int(v) if k in ('kbps', 'offset', 'seconds') else v
        i += 2
    return o

def summarize_decision(x):
    mc = x
    out = ['decision: general=%s directPlay=%s transcode=%s' % (
        mc.get('generalDecisionText'), mc.get('directPlayDecisionText'), mc.get('transcodeDecisionText'))]
    for m in x.iter('Media'):
        out.append('media: container=%s res=%s vcodec=%s acodec=%s ch=%s bitrate=%s' % (
            m.get('container'), m.get('videoResolution'), m.get('videoCodec'), m.get('audioCodec'),
            m.get('audioChannels'), m.get('bitrate')))
        for s in m.iter('Stream'):
            out.append('  stream type=%s codec=%s decision=%s %s%s' % (
                s.get('streamType'), s.get('codec'), s.get('decision'),
                ('%sx%s ' % (s.get('width'), s.get('height'))) if s.get('width') else '',
                ('burn=%s' % s.get('burn')) if s.get('burn') else ''))
        break
    return '\n'.join(out)

def sessions(session):
    try:
        x = get('/transcode/sessions')
    except SystemExit:
        return None
    for t in x.iter('TranscodeSession'):
        if t.get('key', '').endswith(session) or session in t.get('key', ''):
            keep = ('videoDecision', 'audioDecision', 'subtitleDecision', 'speed', 'throttled',
                    'sourceVideoCodec', 'sourceAudioCodec', 'videoCodec', 'audioCodec', 'container',
                    'width', 'height', 'audioChannels', 'transcodeHwRequested', 'transcodeHwDecoding',
                    'transcodeHwEncoding', 'transcodeHwFullPipeline', 'timeStamp', 'maxOffsetAvailable')
            return dict((k, t.get(k)) for k in keep if t.get(k) is not None)
    return None

def stop(session):
    try:
        get('/video/:/transcode/universal/stop?session=%s' % session, raw=True)
    except SystemExit:
        pass

def find():
    secs = get('/library/sections')
    for d in secs.iter('Directory'):
        if d.get('type') not in ('movie', 'show'):
            continue
        typ = '1' if d.get('type') == 'movie' else '4'
        x = get('/library/sections/%s/all?type=%s' % (d.get('key'), typ), timeout=600)
        for v in x.iter('Video'):
            m = v.find('Media')
            if m is None:
                continue
            title = v.get('title') if typ == '1' else '%s %s' % (v.get('grandparentTitle'), v.get('title'))
            print '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s' % (
                d.get('title'), v.get('ratingKey'), m.get('videoCodec'), m.get('videoResolution'),
                m.get('videoProfile'), m.get('videoFrameRate'), m.get('container'), m.get('audioCodec'),
                m.get('bitrate'), title.encode('utf-8'))

def decide(key, o):
    session = 'lumina-' + str(uuid.uuid4())
    x = get('/video/:/transcode/universal/decision?' + params(key, o, session), extra=profile_extra(o))
    print summarize_decision(x)

def fetch(key, out, o):
    session = 'lumina-' + str(uuid.uuid4())
    q = params(key, o, session)
    extra = profile_extra(o)
    print summarize_decision(get('/video/:/transcode/universal/decision?' + q, extra=extra))
    t0 = time.time()
    master = get('/video/:/transcode/universal/start.m3u8?' + q, extra=extra, raw=True)
    sub = [l for l in master.splitlines() if l and not l.startswith('#')][0]
    base = SERVER + '/video/:/transcode/universal/' + sub
    time.sleep(2)    # asking for the playlist at once got 404s for the whole session
    got = 0.0; n = 0; skip = None; f = open(out, 'wb'); info = None
    try:
        while got < o['seconds']:
            pl = None
            for attempt in range(60):      # the playlist 404s until the transcoder has started
                try:
                    pl = get(base, raw=True)
                    break
                except SystemExit, e:
                    last = e
                    time.sleep(0.5)
            if pl is None:
                raise last
            segs = re.findall(r'#EXTINF:([0-9.]+)[^\n]*\n([^#\s][^\n]*)', pl.replace('\r', ''))
            if not segs:
                time.sleep(0.5)
                if time.time() - t0 > 600:
                    raise SystemExit('timed out waiting for segments')
                continue
            if n == 0 and skip is None:
                # the playlist covers the whole item; EXT-X-START marks where the
                # transcoder starts, so begin at the segment holding that time
                m = re.search(r'EXT-X-START:TIME-OFFSET=([0-9.]+)', pl)
                start = float(m.group(1)) if m else 0.0
                t = 0.0; skip = 0
                while skip < len(segs) and t + float(segs[skip][0]) <= start:
                    t += float(segs[skip][0]); skip += 1
            if skip + n >= len(segs):
                raise SystemExit('ran past the end of the playlist')
            dur, name = segs[skip + n]
            url = base.rsplit('/', 1)[0] + '/' + name.strip()
            data = ''
            for attempt in range(240):     # listed segments come back empty until encoded
                try:
                    data = get(url, raw=True)
                except SystemExit:
                    data = ''
                if data:
                    break
                time.sleep(0.5)
            if not data:
                raise SystemExit('segment %s never arrived' % name.strip())
            f.write(data); got += float(dur); n += 1
            sys.stderr.write('\r  segment %d (%.0f s)' % (n, got))
            if info is None and n >= 2:
                info = sessions(session)
    finally:
        f.close()
        info = sessions(session) or info
        stop(session)
    el = time.time() - t0
    print 'saved %s: %.0f s of video in %d segments, %.1f MB, fetched in %.1f s (%.1fx realtime)' % (
        out, got, n, os.path.getsize(out) / 1e6, el, got / el if el else 0)
    if info:
        print 'server: ' + ' '.join('%s=%s' % kv for kv in sorted(info.items()))

def original(key, out, mb):
    x = get('/library/metadata/%s' % key)
    part = x.find('.//Part')
    # without download=1 the part answers 503 to this client (look at this for direct play)
    h = headers(); del h['Accept']
    req = urllib2.Request(SERVER + part.get('key') + '?download=1', headers=h)
    req.add_header('Range', 'bytes=0-%d' % (int(mb) * 1000000 - 1))
    data = urllib2.urlopen(req, timeout=600).read()
    open(out, 'wb').write(data)
    print 'saved %s: %.1f MB of %s' % (out, len(data) / 1e6, part.get('container'))

if __name__ == '__main__':
    a = sys.argv[1:]
    if not a:
        print __doc__ if __doc__ else open(__file__).read().split('import os')[0]
        sys.exit(1)
    if a[0] == 'find':
        find()
    elif a[0] == 'decide':
        decide(a[1], opts(a[2:]))
    elif a[0] == 'original':
        original(a[1], a[2], a[3])
    elif a[0] == 'fetch':
        fetch(a[1], a[2], opts(a[3:]))
    else:
        sys.exit('unknown command ' + a[0])
