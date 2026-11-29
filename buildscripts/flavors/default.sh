#!/bin/bash -e

. ../../include/depinfo.sh
. ../../include/path.sh

if [ "$1" == "build" ]; then
	true
elif [ "$1" == "clean" ]; then
	rm -rf _build$cpu_suffix
	exit 0
else
	exit 255
fi

current_source_dir=$(pwd)
mkdir -p _build$cpu_suffix
cd _build$cpu_suffix

cpu=armv8-a
cpuflags=
asmflags=
if [[ "$cpu_triple" == "aarch64"* ]]; then
	cpu=armv8-a
  	asmflags=" --enable-neon --enable-asm --enable-inline-asm"
elif [[ "$cpu_triple" == "x86_64"* ]]; then
	cpu=x86-64
	asmflags=" --disable-neon --enable-asm --enable-inline-asm"
fi 

gsed -i '/^Libs/ s|-lstdc++| |' $prefix_dir/lib/pkgconfig/*.pc
gsed -i '/^Libs/ s|-lc++_static| |' $prefix_dir/lib/pkgconfig/*.pc
gsed -i '/^Libs/ s|-lc++abi| |' $prefix_dir/lib/pkgconfig/*.pc
gsed -i '/^Libs/ s|-lc++_shared| |' $prefix_dir/lib/pkgconfig/*.pc
gsed -i '/^Libs/ s|-lc++| |' $prefix_dir/lib/pkgconfig/*.pc

# 此时 [PKG_CONFIG_SYSROOT_DIR] 会导致 [PKG_CONFIG_LIBDIR] 搜索到的系统库目录内的库的 include 和 libdir 搜索路径错误，但由于额外指定了正确的 include和链接库搜索目录，因此不影响
export PKG_CONFIG_SYSROOT_DIR="$prefix_dir"
export PKG_CONFIG_LIBDIR="$prefix_dir/usr/lib/pkgconfig:/usr/local/lib/pkgconfig:/usr/local/share/pkgconfig:/usr/lib/pkgconfig:/usr/share/pkgconfig"

extend_args=
if [[ "$current_target_os" == "iOS" ]]; then
	extend_args="--enable-cross-compile"
else 
	extend_args="--enable-appkit"
fi

# - FIX build ios: ld kill 9: ./libavcodec/sinewin_fixed_tablegen > libavcodec/sinewin_fixed_tables.h
# 需要 host-cc 编译一个程序，然后运行生成代码 gen，上述错误即编译有问题，运行时崩溃导致无法生成代码
# export MACOSX_DEPLOYMENT_TARGET=11.0
# export SDKROOT=/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk

# c++std: libjxl、shaderc
# - 链接c++标准库时，如果需要静态链接：
# 	--extra-ldflags="-L$prefix_dir/lib -lm -nostdlib++ -lc++_static -lc++abi"
# - [vulkan] 会增加 5mb 左右的大小
# - metal / appkit / coreimage / avfoundation 在本项目里没有使用者：它们只服务
#   yadif_videotoolbox、coreimage 这些滤镜和 avfoundation 输入输出设备，而滤镜与设备都在白名单里关掉了。
#   显式关闭可以让 configure 少做几次框架探测，也避免链接这些用不到的框架
# - 滤镜白名单：在播放必需项之外补充均衡/动态/空间/调制/修复等音效，以及反交错/锐化降噪/调色/几何/合成等视频滤镜，
#   与 Windows / Android 构建保持一致（headphone 除外：它需要额外的 HRIR 文件；bwdif_cuda 需要 CUDA）
# - 解码器 / 解复用器白名单同样跟 Android 构建保持一致：ffmpeg 9 里已经删掉的旧解码器不再列出，
#   本项目额外启用了 libjxl，所以保留 libjxl* 解码器与 jpegxl_anim 解复用器
# --disable-shared --enable-static：只产出静态库（libav*.a），和静态 libmpv 一起由 mediaxx
# 合并成单个 libmediaxx.dylib，不再产出 libav*.dylib
../configure $extend_args \
	--target-os=darwin --arch=${cpu_triple%%-*} --cpu=$cpu \
	--nm="$NM" --strip=strip --ranlib="$RANLIB" --ar="$AR" --cc="$CC" --cxx="$CXX" \
	--dep-cc="clang" --sysroot=$sysroot_dir \
	--host-cc="clang" --host-cflags="-arch arm64 --target=arm64-apple-macos11.0 -mmacosx-version-min=11.0 -mmacos-version-min=11.0" --host-cppflags="-arch arm64 --target=arm64-apple-macos11.0 -mmacosx-version-min=11.0 -mmacos-version-min=11.0" --host-ldflags="-arch arm64 --target=arm64-apple-macos11.0 -mmacosx-version-min=11.0 -mmacos-version-min=11.0" \
	--pkg-config=pkg-config \
	--pkg-config-flags=--static \
	--stdc=c23 --stdcxx=c++23 \
	--extra-cflags="$CFLAGS -fno-stack-check -Wno-error=int-conversion $cpuflags" \
	--extra-cxxflags="$CXXFLAGS $cpuflags -fno-stack-check" \
	--extra-ldflags="$LDFLAGS $default_ld_cxx_stdlib -lc++ -lm -lpthread" \
	\
	--disable-gpl \
	--enable-nonfree \
	--enable-version3 \
	\
    --disable-debug \
	--disable-shared \
	--enable-static \
	--enable-stripping \
	--enable-runtime-cpudetect \
	--enable-pic \
	--enable-lto=full \
	--enable-hardcoded-tables \
	--enable-optimizations \
	${asmflags} \
	--enable-pthreads \
	\
	--disable-muxers \
	--disable-decoders \
	--disable-encoders \
	--disable-demuxers \
	--disable-parsers \
	--disable-protocols \
	--disable-devices \
	--disable-filters \
	--disable-programs \
	--disable-ffmpeg \
	--disable-ffprobe \
	--disable-swscale-alpha \
	--disable-gray \
	--disable-doc \
	--disable-htmlpages \
	--disable-manpages \
	--disable-podpages \
	--disable-txtpages \
	--disable-xmm-clobber-test \
	--disable-neon-clobber-test \
	--disable-version-tracking \
	\
	--enable-avutil \
	--enable-avcodec \
	--enable-avfilter \
	--enable-avformat \
	--enable-avdevice \
	--enable-swscale \
	--enable-swresample \
	\
	--disable-libmfx \
	--disable-avisynth \
	--disable-vapoursynth \
    --disable-whisper \
	--disable-libbluray \
	--disable-libdvdnav \
	--disable-libdvdread \
	--disable-libmodplug \
	--disable-libopenmpt \
	--disable-libx264 \
	--disable-libx265 \
	--disable-libsrt \
	--disable-libzvbi \
	--disable-libaribcaption \
	--disable-libxvid \
	--disable-libmp3lame \
	--disable-libssh \
	--disable-libvpl \
	--disable-libspeex \
    --disable-libaom \
	--disable-libsvtav1 \
	--disable-libmysofa \
	--disable-libplacebo \
	--disable-libdavs2 \
	--disable-libuavs3d \
	--disable-libfontconfig \
	--disable-libfreetype \
	--disable-libfribidi \
	--disable-libharfbuzz \
	--disable-libass \
	\
	--enable-network \
	--enable-libopus \
	--enable-libsoxr \
	--enable-libvorbis \
	--enable-libbs2b \
	--enable-libvpx \
	--enable-libwebp \
	--enable-libdav1d \
	--enable-lcms2 \
	--enable-libzimg \
	--enable-openssl \
	--enable-libxml2 \
	--enable-libjxl \
	--enable-zlib \
	--enable-bzlib \
	--enable-lzma \
	--enable-iconv \
	\
	--disable-d3d11va \
	--disable-dxva2 \
	--disable-vaapi \
	--disable-vdpau \
	--disable-linux-perf \
	--disable-v4l2-m2m \
	--disable-mmal \
	--disable-jni \
	--disable-mediacodec \
	--disable-vulkan \
    --disable-vulkan-static \
	--disable-metal \
	--disable-appkit \
	--disable-coreimage \
	--disable-avfoundation \
	--enable-videotoolbox \
	--enable-audiotoolbox \
	\
	--enable-hwaccels \
	\
	--disable-indevs \
	--disable-outdevs \
	--enable-indev=lavfi \
	\
	--disable-bsfs \
	--enable-bsf=aac_adtstoasc,chomp,dca_core,dovi_rpu,dovi_split,dts2pts,dump_extradata,dv_error_marker,eac3_core,evc_frame_merge,extract_extradata,filter_units,h264_mp4toannexb,h264_redundant_pps,hapqa_extract,hevc_mp4toannexb,imx_dump_header,mjpeg2jpeg,mjpega_dump_header,mpeg4_unpack_bframes,null,pcm_rechunk,remove_extradata,setts,showinfo,truehd_core \
	\
    --enable-parsers \
    --disable-parser=cook,dvdsub,dvbsub,dvd_nav,g723_1,xma,sipr,bmp,adx \
	\
	--disable-encoders \
    --enable-encoder=mjpeg,mjpeg_*,anull,vnull \
	\
	--disable-decoders \
	--enable-decoder=aac*,ac3*,acelp_*,alac,als,amrnb,amrwb,amv,ansi,anull,ape,apng,atrac*,av1,av1_*,avrn,avrp,avs,avui,bitpacked,cavs,cfhd,clearvideo,dca,dds,dfpwm,dirac,dnxhd,dolby_e,dpx,dsd_*,dss_sp,dst,dvaudio,dvvideo,dxtory,dxv,eac3,eacmv,eightbps,eightsvx_exp,eightsvx_fib,exr,fastaudio,ffv1,ffvhuff,ffwavesynth,fic,fits,flac,flashsv,flashsv2,flv,fmvc,fraps,frwu,ftr,g729,gdv,gif,h261,h263*,h264*,hap,hdr,hevc*,hq_hqa,hqx,huffyuv,hymt,iac,idf,iff_ilbm,imc,imm4,imm5,jpeg2000,jpegls,kgv1,kmvc,lagarith,lead,libdav1d,libopus,libuavs3d,libvorbis,libvpx*,loco,lscr,mace3,mace6,magicyuv,media100,metasound,misc4,mjpeg*,mlp,mmvideo,mobiclip,mp1*,mp2*,mp3*,mpc*,mpeg*,mpl2,msa1,mscc,msmpeg*,msnsiren,msp2,msrle,mss*,msvideo1,mszh,mts2,mv30,mvc1,mvc2,mvdv,mvha,mwsc,mxpeg,notchlc,nuv,on2avc,opus,osq,paf_audio,paf_video,pam,pbm,pcm_*,pcx,pdv,pfm,pgm,pgmyuv,pgx,phm,photocd,pictor,pixlet,pjs,png,ppm,prores,prores_raw,prosumer,ptx,qdraw,qoa,qoi,qpeg,qtrle,r10k,r210,ra_144,ra_288,ralf,rasc,rawvideo,rka,rpza,rscc,rtv1,rv*,s302m,sbc,sga,sgi,sgirle,sheervideo,simbiosis_imx,siren,smackaud,smc,smvjpeg,snow,sp5x,speedhq,speex,srgc,sunrast,svq1,svq3,tak,targa,targa_y216,tdsc,text,theora,tiff,truehd,tscc,tscc2,tta,twinvq,ulti,utvideo,vb,vble,vbn,vc1*,vmix,vnull,vorbis,vp*,vqc,vvc*,wavarc,wavpack,wbmp,wcmv,webp,webp_anim,wmalossless,wmapro,wmav*,wmv*,wnv1,wrapped_avframe,xbin,xbm,xface,xl,xpm,xwd,y41p,ylc,yop,yuv4,zero12v,zerocodec,libjxl* \
	\
	\
	--disable-muxers \
    --enable-muxer=image2*,mjpeg,null \
	\
	--disable-demuxers \
	--enable-demuxer=aa,aac,aax,ac3,ac4,aiff,alp,amr,amrnb,amrwb,apac,ape,apm,apng,apv,asf,asf_o,ast,au,av1,avi,avr,avs,avs2,avs3,bintext,bit,bitpacked,caf,cavsvideo,cdg,cine,concat,dash,data,daud,dfpwm,dirac,dnxhd,dsf,dss,dts,dtshd,dv,eac3,evc,ffmetadata,filmstrip,fits,flac,flic,flv,g722,g726,g726le,g729,gif,h261,h263,h264,hcom,hevc,hls,hnm,iamf,ico,idf,iff,ifv,image2*,image_*,iss,iv8,ivf,lc3,live_flv,loas,luodat,m4v,matroska,mjpeg,mjpeg_2000,mlp,mlv,mov,mp3,mpc,mpc8,mpegps,mpegts,mpegtsraw,mpegvideo,mpjpeg,mtv,mv,mvi,mxf,mxg,nc,nistsphere,nsp,nsv,nut,obu,ogg,oma,osq,paf,pcm_*,pdv,pjs,pmp,pva,pvf,qoa,r3d,rawvideo,rcwt,rka,rm,rsd,rso,s337m,sap,sbc,scd,sdp,sdr2,sdx,sga,siff,simbiosis_imx,sln,smjpeg,sox,spdif,sup,swf,tak,truehd,tta,ty,vc1,vc1t,vividas,vivo,voc,vqf,vvc,w64,wady,wav,wavarc,webm_dash_manifest,webp_anim,wsd,wsvqa,wtv,wv,wve,xa,xbin,xmd,xmv,xwma,yop,yuv4mpegpipe,jpegxl_anim \
	\
    --disable-filters \
	--enable-filter=format \
	--enable-filter=aformat \
	--enable-filter=noformat \
	--enable-filter=hwdownload \
	--enable-filter=hwupload \
	--enable-filter=copy \
	--enable-filter=areverse,reverse \
	--enable-filter=silencedetect,silenceremove \
	--enable-filter=acompressor \
	--enable-filter=alimiter \
	--enable-filter=acopy \
	--enable-filter=aecho \
	--enable-filter=afade \
	--enable-filter=atrim \
	--enable-filter=amovie \
	--enable-filter=apulsator \
	--enable-filter=bs2b \
	--enable-filter=bass \
	--enable-filter=compand \
	--enable-filter=dialoguenhance \
	--enable-filter=equalizer \
	--enable-filter=loudnorm \
	--enable-filter=metadata \
	--enable-filter=pan \
	--enable-filter=stereowiden \
	--enable-filter=stereotools \
	--enable-filter=volume \
	--enable-filter=volumedetect \
	--enable-filter=null,nullsink,nullsrc,anull,anullsink,anullsrc \
	--enable-filter=amix \
	--enable-filter=aselect \
	--enable-filter=atempo \
	--enable-filter=aresample \
	--enable-filter=sinc \
	--enable-filter=sine \
    --enable-filter=vibrato,tremolo \
	--enable-filter=bwdif,vflip,rotate,yadif \
	--enable-filter=treble,highpass,lowpass,highshelf,lowshelf,bandpass,bandreject,allpass,biquad,tiltshelf \
	--enable-filter=acrossfade,sidechaincompress,ametadata,select,trim,movie \
	--enable-filter=testsrc,testsrc2,smptebars,smptehdbars,pal100bars,pal75bars,rgbtestsrc,allrgb,allyuv,color,colorspectrum,haldclutsrc,colorchart,yuvtestsrc,zoneplate \
	--enable-filter=superequalizer,anequalizer,asplit \
	--enable-filter=agate,sidechaingate,mcompand,asoftclip,dynaudnorm,deesser,adynamicequalizer,adynamicsmooth,acontrast \
	--enable-filter=chorus,flanger,aphaser,acrusher,crystalizer,aexciter \
	--enable-filter=haas,extrastereo,virtualbass,asubboost,asubcut,asupercut,asuperpass,asuperstop \
	--enable-filter=adelay,apad,adeclick,adeclip,anlmdn,aeval \
	--enable-filter=unsharp,cas,gblur,avgblur,atadenoise,deband,gradfun \
	--enable-filter=hue,colorbalance,colorlevels,colorchannelmixer,curves,lut,lutrgb,lutyuv \
	--enable-filter=crop,pad,transpose,hflip \
	--enable-filter=overlay,drawbox,drawgrid \
	--enable-filter=split,setpts,asetpts,setsar,setdar,settb,setparams,fps,concat,geq \
	--enable-filter=minterpolate,nlmeans,bm3d,dctdnoiz \
	--enable-filter=surround \
	--enable-filter=ebur128,astats,replaygain,signalstats \
	--enable-filter=blackdetect,vfrdet \
	\
	--disable-protocols \
    --enable-protocol=async,cache,crypto,data,file,pipe,http,https,httpproxy,subfile,tcp,udp,tls
	
	# --enable-protocol=android_content

# - 报错找不到依赖包时，也可能是 configure 尝试使用依赖库编译测试程序失败：
# 	- 其中可能是 cpu平台不正确、符号缺失、缺少 include搜索目录或链接搜索目录、缺少指定链接库名称等原因

make -s -j$cores
make -s DESTDIR="$prefix_dir" install > /dev/null

echo "$(ls -lh $prefix_dir/lib/libav*)"