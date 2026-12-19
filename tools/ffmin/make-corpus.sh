#!/usr/bin/env bash
# 生成多格式测试样片（用 Ubuntu 自带的完整版 ffmpeg 编码），用于对照新旧 ffprobe 的输出、测试取缩略图。
set -u
OUT="${1:-corpus}"; mkdir -p "$OUT"; T="$(mktemp -d)"
ok=0; bad=0
g() { local name="$1"; shift
  if ffmpeg -hide_banner -loglevel error -y "$@" "$OUT/$name" < /dev/null; then echo "OK   $name"; ok=$((ok+1)); else echo "FAIL $name"; bad=$((bad+1)); rm -f "$OUT/$name"; fi; }
V="testsrc2=s=360x640:r=30:d=3"
A="sine=f=440:d=3:sample_rate=48000"
X264=(-c:v libx264 -preset veryfast -pix_fmt yuv420p)
printf '1\n00:00:00,000 --> 00:00:01,500\nHello\n\n2\n00:00:01,500 --> 00:00:03,000\nWorld\n' > "$T/sub.srt"
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "testsrc=s=720x1280:d=1" -frames:v 1 "$T/cover.jpg"

# ---------- 视频 ----------
g v01_h264_aac.mp4            -f lavfi -i $V -f lavfi -i $A "${X264[@]}" -c:a aac -b:a 128k -movflags +faststart -shortest
g v02_h264_aac_moov_end.mp4   -f lavfi -i $V -f lavfi -i $A "${X264[@]}" -c:a aac -shortest
g v03_h265_hvc1.mp4           -f lavfi -i $V -f lavfi -i $A -c:v libx265 -x265-params log-level=error -tag:v hvc1 -c:a aac -shortest
g v04_h265_hev1.mp4           -f lavfi -i $V -f lavfi -i $A -c:v libx265 -x265-params log-level=error -c:a aac -shortest
g v05_h265_10bit_pq.mp4       -f lavfi -i $V -f lavfi -i $A -c:v libx265 -pix_fmt yuv420p10le -tag:v hvc1 \
  -x265-params "log-level=error:colorprim=bt2020:transfer=smpte2084:colormatrix=bt2020nc:master-display=G(13250,34500)B(7500,3000)R(34000,16000)WP(15635,16450)L(10000000,1):max-cll=1000,400" \
  -color_primaries bt2020 -color_trc smpte2084 -colorspace bt2020nc -c:a aac -shortest
g v06_rotate90.mp4            -display_rotation:v:0 90 -i "$OUT/v01_h264_aac.mp4" -c copy
g v07_vfr.mp4                 -f lavfi -i $V -f lavfi -i $A -vf "select='lt(n\,30)+not(mod(n\,3))'" -fps_mode vfr "${X264[@]}" -c:a aac -shortest
g v08_mpeg2_interlaced.ts     -f lavfi -i "testsrc2=s=720x576:r=25:d=3" -f lavfi -i $A -c:v mpeg2video -flags +ilme+ildct -top 1 -b:v 4M -c:a mp2 -shortest
g v09_vp9_opus.webm           -f lavfi -i $V -f lavfi -i $A -c:v libvpx-vp9 -deadline realtime -cpu-used 8 -b:v 500k -c:a libopus -shortest
g v10_vp8_vorbis.webm         -f lavfi -i $V -f lavfi -i $A -c:v libvpx -b:v 500k -c:a libvorbis -shortest
g v11_av1_opus.mkv            -f lavfi -i $V -f lavfi -i $A -c:v libaom-av1 -cpu-used 8 -row-mt 1 -b:v 300k -c:a libopus -shortest
g v12_av1_aac.mp4             -f lavfi -i $V -f lavfi -i $A -c:v libaom-av1 -cpu-used 8 -row-mt 1 -b:v 300k -c:a aac -shortest
g v13_mkv_multi.mkv           -f lavfi -i $V -f lavfi -i $A -f lavfi -i "sine=f=880:d=3" -i "$T/sub.srt" -map 0 -map 1 -map 2 -map 3 \
  "${X264[@]}" -c:a:0 ac3 -c:a:1 aac -c:s srt -metadata:s:a:0 language=eng -metadata:s:a:1 language=chi -metadata:s:s:0 language=eng -shortest
g v14_mpeg4_mp3.avi           -f lavfi -i $V -f lavfi -i $A -c:v mpeg4 -vtag xvid -q:v 4 -c:a libmp3lame -shortest
g v15_wmv2_wma.wmv            -f lavfi -i $V -f lavfi -i $A -c:v wmv2 -b:v 1M -c:a wmav2 -shortest
g v16_flv1_mp3.flv            -f lavfi -i $V -f lavfi -i $A -c:v flv -b:v 1M -c:a libmp3lame -ar 44100 -shortest
g v17_h263_amr.3gp            -f lavfi -i "testsrc2=s=352x288:r=15:d=3" -f lavfi -i $A -c:v h263 -c:a libopencore_amrnb -ar 8000 -ac 1 -b:a 12.2k -shortest
g v18_prores_pcm.mov          -f lavfi -i $V -f lavfi -i $A -c:v prores_ks -profile:v 2 -c:a pcm_s24le -shortest
g v19_mjpeg_pcm.avi           -f lavfi -i $V -f lavfi -i $A -c:v mjpeg -q:v 3 -c:a pcm_s16le -shortest
g v20_mpeg1_mp2.mpg           -f lavfi -i "testsrc2=s=352x240:r=30:d=3" -f lavfi -i $A -c:v mpeg1video -b:v 1M -c:a mp2 -shortest
g v21_h264_ac3.m2ts           -f lavfi -i $V -f lavfi -i $A "${X264[@]}" -c:a ac3 -f mpegts -mpegts_m2ts_mode 1 -shortest
g v22_h264_ac3.mts            -f lavfi -i $V -f lavfi -i $A "${X264[@]}" -c:a ac3 -f mpegts -shortest
g v23_embedded_cover.mp4      -i "$OUT/v01_h264_aac.mp4" -i "$T/cover.jpg" -map 0 -map 1 -c copy -disposition:v:1 attached_pic
g v24_black_intro.mp4         -f lavfi -i "color=black:s=360x640:r=30:d=2" -f lavfi -i "testsrc2=s=360x640:r=30:d=2" -filter_complex "[0][1]concat=n=2:v=1:a=0" "${X264[@]}"
g v25_fade_in.mp4             -f lavfi -i "testsrc2=s=360x640:r=30:d=4" -vf "fade=in:0:60" "${X264[@]}"
g v26_white_intro.mp4         -f lavfi -i "color=white:s=360x640:r=30:d=1.5" -f lavfi -i "testsrc2=s=360x640:r=30:d=2" -filter_complex "[0][1]concat=n=2:v=1:a=0" "${X264[@]}"
g v27_all_black.mp4           -f lavfi -i "color=black:s=360x640:r=30:d=4" "${X264[@]}"
g v28_eac3_movtext.mp4        -f lavfi -i $V -f lavfi -i $A -i "$T/sub.srt" -map 0 -map 1 -map 2 "${X264[@]}" -c:a eac3 -c:s mov_text -shortest
g v29_h264.m4v                -f lavfi -i $V -f lavfi -i $A "${X264[@]}" -c:a aac -f mp4 -shortest
g v30_sar43.mp4               -f lavfi -i $V -vf setsar=4/3 "${X264[@]}"
g v31_h264_422_10bit.mov      -f lavfi -i $V -c:v libx264 -preset veryfast -pix_fmt yuv422p10le
g v32_h264_444.mp4            -f lavfi -i $V -c:v libx264 -preset veryfast -pix_fmt yuv444p
g v33_1080x1920_8M.mp4        -f lavfi -i "testsrc2=s=1080x1920:r=30:d=2" -f lavfi -i $A "${X264[@]}" -b:v 8M -c:a aac -b:a 192k -shortest
g v34_fullrange.mp4           -f lavfi -i $V -c:v libx264 -preset veryfast -pix_fmt yuvj420p -color_range pc -colorspace bt709 -color_primaries bt709 -color_trc bt709
g v35_mpeg4_aac.3gp           -f lavfi -i "testsrc2=s=352x288:r=15:d=3" -f lavfi -i $A -c:v mpeg4 -c:a aac -ar 16000 -ac 1 -shortest
g v36_hevc_flac.mkv           -f lavfi -i $V -f lavfi -i $A -c:v libx265 -x265-params log-level=error -c:a flac -shortest
g v37_dnxhr.mov               -f lavfi -i "testsrc2=s=640x360:r=25:d=2" -c:v dnxhd -profile:v dnxhr_lb -pix_fmt yuv422p
g v38_23976.mp4               -f lavfi -i "testsrc2=s=360x640:r=24000/1001:d=3" -f lavfi -i $A "${X264[@]}" -c:a aac -shortest
g v39_2997.mp4                -f lavfi -i "testsrc2=s=360x640:r=30000/1001:d=3" -f lavfi -i $A "${X264[@]}" -c:a aac -ar 44100 -shortest
g v40_no_audio.mp4            -f lavfi -i $V "${X264[@]}"

# ---------- 音频 ----------
g a01.mp3                     -f lavfi -i $A -c:a libmp3lame -b:a 192k -ar 44100
g a02_s16.wav                 -f lavfi -i $A -c:a pcm_s16le
g a03_s24.wav                 -f lavfi -i $A -c:a pcm_s24le
g a04_adts.aac                -f lavfi -i $A -c:a aac -b:a 128k
g a05_aac.m4a                 -f lavfi -i $A -c:a aac -b:a 128k
g a06_alac.m4a                -f lavfi -i $A -c:a alac
g a07.flac                    -f lavfi -i $A -c:a flac
g a08_vorbis.ogg              -f lavfi -i $A -c:a libvorbis
g a09.opus                    -f lavfi -i $A -c:a libopus
g a10_wmav2.wma               -f lavfi -i $A -c:a wmav2
g a11_amrnb.amr               -f lavfi -i $A -c:a libopencore_amrnb -ar 8000 -ac 1 -b:a 12.2k
g a12.aiff                    -f lavfi -i $A -c:a pcm_s16be
g a13_cover.mp3               -f lavfi -i $A -i "$T/cover.jpg" -map 0 -map 1 -c:a libmp3lame -c:v copy -id3v2_version 3 -disposition:v attached_pic
g a14_51.m4a                  -f lavfi -i "sine=f=440:d=3:sample_rate=48000" -af "pan=5.1|c0=c0|c1=c0|c2=c0|c3=c0|c4=c0|c5=c0" -c:a aac -b:a 384k
g a15_24bit.flac              -f lavfi -i "sine=f=440:d=3:sample_rate=96000" -c:a flac -sample_fmt s32 -bits_per_raw_sample 24
g a16_32k.mp3                 -f lavfi -i "sine=f=440:d=3:sample_rate=32000" -c:a libmp3lame
g a17_f32.wav                 -f lavfi -i $A -c:a pcm_f32le
g a18_vbr.mp3                 -f lavfi -i $A -c:a libmp3lame -q:a 4
g a19_mp2.mp3                 -f lavfi -i $A -c:a mp2 -f mp3

# ---------- 图片（只测缩略图解码） ----------
g i01.jpg                     -f lavfi -i "testsrc2=s=720x1280" -frames:v 1
g i02.png                     -f lavfi -i "testsrc2=s=720x1280" -frames:v 1
g i03.webp                    -f lavfi -i "testsrc2=s=720x1280" -frames:v 1 -c:v libwebp
g i04.gif                     -f lavfi -i "testsrc2=s=320x320" -frames:v 1
g i05.bmp                     -f lavfi -i "testsrc2=s=320x320" -frames:v 1
g i06.tif                     -f lavfi -i "testsrc2=s=320x320" -frames:v 1

echo "corpus: ok=$ok fail=$bad"; ls -la "$OUT" | head -100; rm -rf "$T"
