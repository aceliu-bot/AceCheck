#!/usr/bin/env bash
# 精简版 FFmpeg（ffmpeg + ffprobe）的组件清单，Windows / Mac 共用。LGPL，不带任何外部库。
# 原则：读格式用的「解复用器 / 解析器」全部保留（ffprobe 结果与完整版一致的关键）；
#       解码器只留常见音视频编码；编码器 / 滤镜只留取缩略图需要的。
DECODERS="h264,hevc,vvc,av1,vp8,vp9,mpeg4,msmpeg4v1,msmpeg4v2,msmpeg4v3,wmv1,wmv2,wmv3,wmv3image,vc1,vc1image,\
mpeg1video,mpeg2video,h263,h263p,h263i,flv,vp6,vp6a,vp6f,prores,dnxhd,mjpeg,mjpegb,png,apng,webp,gif,bmp,tiff,\
rawvideo,theora,dvvideo,svq3,cfhd,qtrle,ffv1,huffyuv,utvideo,v210,jpeg2000,\
aac,aac_fixed,aac_latm,mp3,mp3float,mp2,mp2float,mp1,mp1float,ac3,ac3_fixed,eac3,dca,truehd,mlp,flac,alac,opus,vorbis,\
wmav1,wmav2,wmapro,wmalossless,wmavoice,amrnb,amrwb,ape,tta,wavpack,gsm,gsm_ms,qdm2,qdmc,speex,pcm*,adpcm*,\
mov_text,subrip,srt,ass,ssa,webvtt,dvbsub,dvdsub,pgssub,text"
ENCODERS="mjpeg,png,wrapped_avframe,rawvideo"
MUXERS="image2,null,rawvideo"
FILTERS="buffer,buffersink,abuffer,abuffersink,format,aformat,null,anull,aresample,scale,fps,signalstats,metadata,select,\
transpose,hflip,vflip,rotate,crop,pad,trim,atrim,setpts,setsar,entropy,blackdetect,blackframe,thumbnail,split,copy,showinfo"

FFMIN_FLAGS=(
  --disable-autodetect --disable-network --disable-doc --disable-ffplay --disable-debug
  --enable-ffmpeg --enable-ffprobe --enable-zlib
  --disable-devices --disable-hwaccels
  --enable-demuxers --enable-parsers --enable-bsfs
  --disable-decoders "--enable-decoder=$DECODERS"
  --disable-encoders "--enable-encoder=$ENCODERS"
  --disable-muxers "--enable-muxer=$MUXERS"
  --disable-filters "--enable-filter=$FILTERS"
  --disable-protocols --enable-protocol=file,pipe
  --enable-static --disable-shared
)
