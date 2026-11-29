#!/bin/bash -e

. ../../include/depinfo.sh
. ../../include/path.sh

build=_build$cpu_suffix

if [ "$1" == "build" ]; then
	true
elif [ "$1" == "clean" ]; then
	rm -rf _build$cpu_suffix
	exit 0
else
	exit 255
fi

unset CC CXX # meson wants these unset

# 清理标准库依赖
gsed -i '/^Libs/ s|-lstdc++| |' $prefix_dir/lib/pkgconfig/*.pc
gsed -i '/^Libs/ s|-lc++_static| |' $prefix_dir/lib/pkgconfig/*.pc
gsed -i '/^Libs/ s|-lc++abi| |' $prefix_dir/lib/pkgconfig/*.pc
gsed -i '/^Libs/ s|-lc++_shared| |' $prefix_dir/lib/pkgconfig/*.pc
gsed -i '/^Libs/ s|-lc++| |' $prefix_dir/lib/pkgconfig/*.pc

# 可用于限制导出的符号
# CFLAGS、CXXFLAGS 中添加  -fvisibility=hidden
# -Wl,--undefined-version,--version-script=$mpv_EXPORT_IDS
mpv_EXPORT_IDS=$build_home_dir/buildscripts/mpv-export.lds

export C_INCLUDE_PATH=$prefix_dir/include:$C_INCLUDE_PATH
export CPLUS_INCLUDE_PATH=$sysroot_dir/usr/include/c++/v1:$prefix_dir/include:$CPLUS_INCLUDE_PATH

# 零拷贝硬解（--hwdec=videotoolbox）说明：
# - macOS：把 VideoToolbox 的帧直接映射成 GL 纹理的代码是 video/out/hwdec/hwdec_mac_gl.c，
#   它只用 CGL + IOSurface，不需要 cocoa 窗口；但上游要求先有 gl-cocoa（进而要求 cocoa，
#   会把 AppKit 那一整套编进 libmpv，并且 cocoa 还需要 mpv 的 Swift 部分才不会缺符号）。
#   我们用 libmpv 的 OpenGL 渲染 API（plain-gl），所以这里 cocoa / gl-cocoa 保持关闭，
#   只打开 videotoolbox-gl；meson 里放宽启用条件的补丁见
#   patches/mpv/mpv-videotoolbox-gl-without-cocoa.patch
# - iOS：零拷贝由 ios-gl 提供（已开启），不要开 videotoolbox-gl：
#   那会去编译 macOS 专用的 hwdec_mac_gl.c，而 iOS SDK 没有 OpenGL.framework，必然编译失败
# - videotoolbox-pl 需要 vulkan（libplacebo 也要带 vulkan），本项目不做，保持关闭
target_os=
target_options=
if [[ "$current_target_os" == "iOS" ]]; then
	target_os=arm64-apple-ios13.0
	target_options="-Dcoreaudio=disabled -Daudiounit=enabled -Davfoundation=disabled -Dios-gl=enabled -Dcocoa=disabled -Dgl-cocoa=disabled -Dvideotoolbox-gl=disabled -Dvideotoolbox-pl=disabled -Dmacos-cocoa-cb=disabled -Dswift-build=disabled"
else 
	target_os=arm64-apple-macos11.0
	target_options="-Dcoreaudio=enabled -Daudiounit=disabled -Davfoundation=enabled -Dios-gl=disabled -Dcocoa=disabled -Dgl-cocoa=disabled -Dvideotoolbox-gl=enabled -Dvideotoolbox-pl=disabled -Dmacos-cocoa-cb=disabled -Dswift-build=disabled"
fi

# mpv 0.42 新增了几个会自动探测的可选依赖：dvda（libdvdread）、libcurl（流后端）、
# subrandr（字幕渲染）。不显式关掉时，编译机装了对应的开发包就会链进来，产物多出运行期依赖
# c++std: libjxl、shaderc
# 由 mediaxx 静态链接标准库并导出符号，libmpv 用 --default-library=static 产出 libmpv.a
LDFLAGS="$LDFLAGS -L$prefix_dir/lib/ $default_ld_cxx_stdlib -lm -liconv" CFLAGS="$CFLAGS " CXXFLAGS="$CXXFLAGS " meson setup $build \
	--cross-file "$prefix_dir/crossfile.txt" \
	--default-library=static \
	--libdir=lib \
	--prefix=/usr/local \
	--prefer-static \
    -Dbuildtype=release \
    -Db_lto=true \
	-Db_lto_mode=default \
	-Db_ndebug=true \
	-Dc_args="$CFLAGS " \
	-Dcpp_args="$CXXFLAGS " \
	-Dc_link_args="-L$prefix_dir/lib/ -lm -liconv" \
	-Dcpp_link_args="-L$prefix_dir/lib/ -lm -liconv" \
	-Dobjc_args="-F$sysroot_dir/System/Library/Frameworks/ -I$sysroot_dir/usr/include -I$prefix_dir/include" \
	-Dobjcpp_args="-F$sysroot_dir/System/Library/Frameworks/ -I$sysroot_dir/usr/include -I$prefix_dir/include" \
	-Dswift-flags="-target $target_os -sdk $sysroot_dir -sysroot $sysroot_dir -F$sysroot_dir/System/Library/Frameworks/ -I$sysroot_dir/usr/include -I$prefix_dir/include" \
	-Ddebug=false \
	-Doptimization=3 \
	-Dlibmpv=true \
 	-Dcplayer=false \
	-Dgpl=false \
    -Dbuild-date=false \
	\
	-Dhtml-build=disabled \
	-Dmanpage-build=disabled \
	-Dpdf-build=disabled \
	\
	-Dcplugins=disabled \
	-Dlua=disabled \
	-Djavascript=disabled \
	-Dtests=false \
	-Dsubrandr=disabled \
	\
	-Dlibbluray=disabled \
	-Ddvdnav=disabled \
	-Ddvbin=disabled \
	-Dcdda=disabled \
	-Ddvda=disabled \
	-Djpeg=disabled \
	-Dvapoursynth=disabled \
	\
	-Duchardet=enabled \
	-Diconv=enabled \
	-Dlibarchive=enabled \
	-Drubberband=enabled \
	-Dlcms2=enabled \
	-Dlibcurl=disabled \
	\
	-Dalsa=disabled \
	-Dpipewire=disabled \
	-Dpulse=disabled \
	-Dsdl2-audio=disabled \
    -Dopensles=disabled \
	\
	-Dplain-gl=enabled \
	-Dgl=enabled \
	${target_options} \
	-Dx11=disabled \
	-Dwayland=disabled \
	-Degl=disabled \
	-Dvaapi-drm=disabled \
	-Dvulkan=disabled \
	-Dsdl2-video=disabled \
	-Dcaca=disabled \
	-Dsixel=disabled \
	\
	-Dcuda-hwaccel=disabled \
	-Dcuda-interop=disabled \


"${MY_NINJA_EXE_DIR}/ninja" -C $build -j$cores
DESTDIR="$prefix_dir" "${MY_NINJA_EXE_DIR}/ninja" -C $build install

