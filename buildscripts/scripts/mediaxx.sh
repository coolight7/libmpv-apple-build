#!/bin/bash -e

cd src

. ../../../include/depinfo.sh
. ../../../include/path.sh

if [ "$1" == "build" ]; then
	true
elif [ "$1" == "clean" ]; then
	rm -rf _build$cpu_suffix
	exit 0
else
	exit 255
fi

# 当只需要重新构建 mediaxx ，避免重复构建ffmpeg时启用
# pushd $PWD
# (. ../../../include/backup_restore_dll.sh $prefix_dir/lib/) || true
# popd

# mediaxx 的依赖库（cxx_utilxx_base / cxx_utilxx）需要 Boost 头文件，
# 头文件由 download-deps.sh 解包到 deps/boost（该目录下应当有 boost/ 子目录）
# 脚本开头是 set -e，取不到目录时不能让赋值直接中断脚本，所以接一个 || true
boost_dir="$(cd ../../boost 2>/dev/null && pwd || true)"
if [ -z "$boost_dir" ] || [ ! -f "$boost_dir/boost/version.hpp" ]; then
	echo "缺少 Boost 头文件: deps/boost/boost/version.hpp，请先执行 ./download.sh" >&2
	exit 255
fi

build=_build$cpu_suffix

mkdir -p $build
cd $build

# 清理标准库依赖
gsed -i '/^Libs/ s|-lstdc++| |' $prefix_dir/lib/pkgconfig/*.pc
gsed -i '/^Libs/ s|-lc++_static| |' $prefix_dir/lib/pkgconfig/*.pc
gsed -i '/^Libs/ s|-lc++abi| |' $prefix_dir/lib/pkgconfig/*.pc
gsed -i '/^Libs/ s|-lc++_shared| |' $prefix_dir/lib/pkgconfig/*.pc
gsed -i '/^Libs/ s|-lc++| |' $prefix_dir/lib/pkgconfig/*.pc

# 共享符号，编译 mediaxx 时开启导出全部符号，并让 mpv 尽量动态链接
# mediaxx: EXPORT_ALL_SYMBOL=ON
# mpv: --prefer-static

export PKG_CONFIG_SYSROOT_DIR="$prefix_dir"
export PKG_CONFIG_LIBDIR="$prefix_dir/usr/lib/pkgconfig:/usr/local/lib/pkgconfig:/usr/local/share/pkgconfig:/usr/lib/pkgconfig:/usr/share/pkgconfig"

extend_fw_arg=
if [[ "$current_target_os" == "iOS" ]]; then
	extend_fw_arg="-framework AVFoundation -framework OpenGLES"
else 
	extend_fw_arg="-framework AVFoundation -framework CoreAudio -framework Foundation -framework CoreFoundation "
fi

# libass 等 meson 依赖调用的是系统 iconv 的 iconv_open/iconv_close，
# 而前缀里的 GNU libiconv 只导出 libiconv_*，两者符号名不同、必须都带上，
# 这里显式把系统 libiconv 的 stub 作为链接输入补进来
iconv_stub_arg=
if [ -f "$sysroot_dir/usr/lib/libiconv.tbd" ]; then
	iconv_stub_arg="$sysroot_dir/usr/lib/libiconv.tbd"
else
	echo "警告: 未找到 $sysroot_dir/usr/lib/libiconv.tbd，合并后可能缺少 iconv_open" >&2
fi

cpu=
[[ "$cpu_triple" == "aarch64"* ]] && cpu=aarch64
[[ "$cpu_triple" == "x86_64"* ]] && cpu=x86_64
[[ "$cpu_triple" == "i686"* ]] && cpu=x86

# BUILD_SHARED_LIBS 必须是 OFF：依赖库（fmt / simdjson / uchardet / libiconv-native / html2md）
# 在命令行 -D 面前会读到 cache 里的值，给 ON 时它们会编成 dylib，libmediaxx.dylib 就多出运行期依赖
# （应用里没带这些库时 dlopen 直接失败）。mediaxx 自己的目标是 add_library(mediaxx SHARED ...)，
# 不受这个变量影响。
# cxx_utilxx 用到 OpenSSL，而静态 libssl.a / libcrypto.a 自己的依赖（zlib / zstd / brotli）
# 没有写在它的 CMakeLists 里；macOS 的动态库默认不允许带未定义符号，必须在链接行末尾补上这几个库
# （CMAKE_CXX_STANDARD_LIBRARIES 排在其它链接项之后，静态库才解析得到符号）
# CMAKE_FIND_ROOT_PATH 指向前缀目录后，config 模式的 find_package 只在根目录里找；
# mediaxx 的依赖库要的 BoostConfig.cmake 是它自己在构建目录里生成的（mediaxx-deps/boost/...），
# 所以把这一项放开成 BOTH
LDFLAGS="$LDFLAGS $extend_fw_arg $default_ld_cxx_stdlib_mediaxx -lm" CFLAGS="$CFLAGS " CXXFLAGS="$CXXFLAGS " "${MY_CMAKE_EXE_DIR}/cmake" -S.. -B. \
    -G Ninja \
    -DCMAKE_SYSTEM_NAME=${current_target_os} \
    -DCMAKE_SYSTEM_PROCESSOR=${cpu} \
    -DCMAKE_OSX_SYSROOT=${sysroot_dir} \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=${CMAKE_DEPLOYMENT_TARGET} \
    -DCMAKE_FIND_ROOT_PATH=${prefix_dir} \
    -DCMAKE_C_FLAGS="$CFLAGS -Wno-error=int-conversion ${cpuflags}" \
    -DCMAKE_CXX_FLAGS="$CXXFLAGS $extend_fw_arg " \
    -DCMAKE_SHARED_LINKER_FLAGS="$LDFLAGS $extend_fw_arg $iconv_stub_arg $default_ld_cxx_stdlib_mediaxx -lm" \
    -DCMAKE_CXX_STANDARD_LIBRARIES="-lz -lzstd -lbrotlienc -lbrotlidec -lbrotlicommon -lm" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_LIBDIR=lib \
    -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=ON \
    -DEXPORT_ALL_SYMBOL=OFF \
    -DSTATIC_LINK_FFMPEG=ON \
    -DSTATIC_LINK_LIBMPV=ON \
    -DBUILD_SHARED_LIBS=OFF \
    -DMEDIAXX_BOOST_INCLUDE="$boost_dir" \
    -DMEDIAXX_OPENSSL_ROOT="$prefix_dir" \
    -DXX_INSTALL_DIR="$prefix_dir" \
    -DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=BOTH \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \


"${MY_NINJA_EXE_DIR}/ninja" -C .
DESTDIR="$prefix_dir" "${MY_NINJA_EXE_DIR}/ninja" -C . install

# (. ../../../../include/backup_dll.sh $prefix_dir/lib/) || true
