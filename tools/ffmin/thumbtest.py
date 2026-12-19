#!/usr/bin/env python3
"""按 CMS 现行规则（server/src/mediaProbe.ts + mediaFormat.ts pickCoverTime）取视频缩略图，用于验证精简版 ffmpeg。
用法: thumbtest.py <ffmpeg> <ffprobe> <样片目录> <输出目录>
输出: 输出目录/thumbs.json（每个文件：来源 embedded/frame/fallback/none、取帧秒数、缩略图 md5）+ 缩略图 jpg + stats 文本。
图片文件：直接解码缩到 320 宽，只验证能否解码。"""
import hashlib, json, os, re, subprocess, sys

SCAN_SECONDS, SCAN_FPS, MIN_RANGE = 10, 2, 24
BX = []
IMG = {'.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp', '.tif', '.tiff'}
AUD = {'.mp3', '.wav', '.aac', '.m4a', '.flac', '.ogg', '.wma', '.amr', '.opus', '.aiff', '.aif'}


def run(args):
    p = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if p.returncode != 0:
        raise RuntimeError(p.stderr.decode('utf-8', 'replace')[-400:])
    return p.stdout


def pick_cover_time(text):
    time, values = None, {}

    def flush():
        if time is None:
            return None
        rng = max(values.get('YHIGH', 0) - values.get('YLOW', 0), values.get('UHIGH', 0) - values.get('ULOW', 0),
                  values.get('VHIGH', 0) - values.get('VLOW', 0))
        return time if rng >= MIN_RANGE else None
    for line in text.splitlines():
        m = re.search(r'pts_time:([0-9.]+)', line)
        if m:
            hit = flush()
            if hit is not None:
                return hit
            time, values = float(m.group(1)), {}
            continue
        kv = re.search(r'lavfi\.signalstats\.([A-Z]+)=([0-9.]+)', line)
        if kv:
            values[kv.group(1)] = float(kv.group(2))
    return flush()


def md5(path):
    return hashlib.md5(open(path, 'rb').read()).hexdigest() if os.path.exists(path) else None


def main():
    ff, fp, src, out = sys.argv[1:5]
    global BX
    if len(sys.argv) > 5 and sys.argv[5] == 'bitexact':
        BX = ['-sws_flags', 'bicubic+accurate_rnd+full_chroma_int+bitexact', '-fflags', '+bitexact', '-flags', '+bitexact']
    os.makedirs(out, exist_ok=True)
    res = {}
    for name in sorted(os.listdir(src)):
        f = os.path.join(src, name); ext = os.path.splitext(name)[1].lower(); base = os.path.splitext(name)[0]
        jpg = os.path.join(out, base + '.jpg'); r = {'source': 'none', 'at': None}
        try:
            if ext in IMG:
                run([ff, '-hide_banner', '-y', '-loglevel', 'error'] + BX + ['-i', f, '-frames:v', '1', '-vf', 'scale=320:-2', '-q:v', '2', jpg])
                r['source'] = 'image'
            else:
                info = json.loads(run([fp, '-v', 'quiet', '-print_format', 'json', '-show_format', '-show_streams', f]))
                vs = [s for s in info.get('streams', []) if s.get('codec_type') == 'video']
                cover = next((s for s in vs if s.get('disposition', {}).get('attached_pic') == 1), None)
                main_v = next((s for s in vs if s.get('disposition', {}).get('attached_pic') != 1), None)
                if ext in AUD and cover is None:
                    r['source'] = 'audio-icon'
                elif cover is not None:
                    run([ff, '-hide_banner', '-y', '-loglevel', 'error'] + BX + ['-i', f, '-map', '0:%d' % cover['index'], '-frames:v', '1', '-q:v', '2', jpg])
                    r['source'] = 'embedded'
                elif main_v is not None:
                    stats = os.path.join(out, base + '.stats.txt')
                    if os.path.exists(stats): os.remove(stats)
                    # 滤镜参数里的路径：相对路径，避免 Windows 盘符冒号被当成参数分隔
                    cwd = os.getcwd(); os.chdir(out)
                    try:
                        subprocess.run([ff, '-hide_banner', '-loglevel', 'error'] + BX + ['-t', str(SCAN_SECONDS), '-i', f, '-map', '0:%d' % main_v['index'], '-an',
                                        '-vf', 'fps=%d,scale=160:-2,signalstats,metadata=print:file=%s' % (SCAN_FPS, base + '.stats.txt'), '-f', 'null', '-'],
                                       stdout=subprocess.PIPE, stderr=subprocess.PIPE)
                    finally:
                        os.chdir(cwd)
                    text = open(stats, encoding='utf-8', errors='replace').read() if os.path.exists(stats) else ''
                    at = pick_cover_time(text)
                    if at is not None:
                        r['source'] = 'frame'
                    else:
                        d = float(info.get('format', {}).get('duration') or 0)
                        at = round(d / 2, 2) if d else 1
                        r['source'] = 'fallback'
                    r['at'] = at
                    args = [ff, '-hide_banner', '-y', '-loglevel', 'error'] + BX
                    if at and at > 0: args += ['-ss', str(at)]
                    run(args + ['-i', f, '-map', '0:%d' % main_v['index'], '-frames:v', '1', '-q:v', '2', jpg])
                    r['stats_md5'] = hashlib.md5(text.encode()).hexdigest()
        except Exception as e:  # noqa
            r['error'] = str(e)[-300:]
        r['jpg_md5'] = md5(jpg)
        res[name] = r
        print(name, r)
    json.dump(res, open(os.path.join(out, 'thumbs.json'), 'w'), indent=1, ensure_ascii=False)


if __name__ == '__main__':
    main()
