"""Private cross-compilation of the pinned Apple player dependencies."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile

import native_rust
from rebuild_support import TARGETS
from native_credits import INDEX, digest

SOURCES = {r["id"]: r for r in json.loads(INDEX.read_text())["archives"]}
RECIPE = Path(__file__).read_bytes()
RECIPE_HASH = hashlib.sha256(RECIPE).hexdigest()
COMPONENTS = ("gmp", "nettle", "gnutls", "openssl", "libunibreak", "libfribidi", "libfreetype",
              "libharfbuzz", "libass", "libbluray", "libdav1d", "libuchardet", "lcms2", "libshaderc",
              "vulkan", "libdovi", "libplacebo")
KEYS = ["macos/arm64", "ios/arm64", "tvos/arm64", "macos/x86_64"]


def output(*args):
    return subprocess.check_output(args, text=True).strip()


class Build:
    def __init__(self, base, sources, key, work, jobs):
        self.base = base
        self.sources = sources
        self.key = key
        self.work = work
        self.jobs = str(jobs)
        self.platform, self.arch = key.split("/")
        self.system, sdk, self.minimum = TARGETS[self.platform]
        self.sdk = output("xcrun", "--sdk", sdk, "--show-sdk-path")
        self.target = self.arch + "-apple-" + self.platform + self.minimum
        self.prefix = base / "prefix" / key
        self.prefix.mkdir(parents=True, exist_ok=True)
        self.env = dict(os.environ, PKG_CONFIG_PATH="", PKG_CONFIG_LIBDIR=str(self.prefix / "lib/pkgconfig"),
                        CMAKE_BUILD_PARALLEL_LEVEL=self.jobs, ZERO_AR_DATE="1")
        for var in ("SDKROOT", "CPATH", "LIBRARY_PATH", "CFLAGS", "CXXFLAGS", "LDFLAGS", "MACOSX_DEPLOYMENT_TARGET"):
            self.env.pop(var, None)
        self.record = dict(target=self.target, sdk=output("xcrun", "--sdk", sdk, "--show-sdk-build-version"),
                           xcode=output("xcodebuild", "-version"), recipe=RECIPE_HASH,
                           sources={}, commands=[], archives={})

    def source(self, name, dst=None):
        path, = self.sources.glob(name + ".tar.*")
        row = SOURCES[name]
        if digest(path) != row["sha256"]:
            raise ValueError(f"Unverified source {name}")
        self.record["sources"][name] = row["sha256"]
        tmp = self.work / ("unpack-" + name)
        tmp.mkdir()
        with tarfile.open(path) as src:
            src.extractall(tmp, filter="data")
        root, = tmp.iterdir()
        if dst:
            dst.parent.mkdir(exist_ok=True, parents=True)
            root.rename(dst)
            return dst
        return root

    def run(self, *args, cwd=None, **env):
        args = list(map(str, args))
        self.record["commands"].append(dict(args=args, cwd=str(cwd or self.work), env=env))
        print("+", *args, flush=True)
        if args[0].endswith("/cargo"):
            log = self.base / ("libdovi-" + self.key.replace("/", "-") + ".log")
            with log.open("w") as stream:
                subprocess.run(args, cwd=cwd or self.work, env={**self.env, **env},
                               stdout=stream, stderr=subprocess.STDOUT, check=True)
        else:
            subprocess.run(args, cwd=cwd or self.work, env={**self.env, **env}, check=True)

    def cmake(self, root, *opts, target):
        b = self.work / "build"
        self.run("cmake", "-G", "Ninja", "-S", root, "-B", b, "-DCMAKE_POLICY_VERSION_MINIMUM=3.5",
                 "-DFETCHCONTENT_FULLY_DISCONNECTED=ON", "-DCMAKE_BUILD_TYPE=Release",
                 "-DCMAKE_INSTALL_PREFIX=" + str(self.prefix), "-DBUILD_SHARED_LIBS=OFF",
                 "-DCMAKE_SYSTEM_NAME=" + self.system, "-DCMAKE_SYSTEM_PROCESSOR=" + self.arch,
                 "-DCMAKE_OSX_ARCHITECTURES=" + self.arch, "-DCMAKE_OSX_SYSROOT=" + self.sdk,
                 "-DCMAKE_OSX_DEPLOYMENT_TARGET=" + self.minimum,
                 "-DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY", *opts)
        self.run("cmake", "--build", b, "--target", target)
        return b

    def save(self, src, target):
        if output("xcrun", "lipo", "-archs", src) != self.arch:
            raise ValueError("Unexpected CPU in " + str(src))
        dest = self.base / "replace" / self.key / (target + ".a")
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src, dest)
        self.record["archives"][target] = digest(dest)

    def libshaderc(self):
        src = self.source("libshaderc")
        for dep in ["glslang", "spirv-headers", "spirv-tools"]:
            self.source(dep, src / "third_party" / dep)
        b = self.cmake(src, "-DSHADERC_SKIP_TESTS=ON", "-DSHADERC_SKIP_EXAMPLES=ON",
                       "-DSHADERC_SKIP_COPYRIGHT_CHECK=ON", "-DENABLE_EXCEPTIONS=ON",
                       "-DENABLE_GLSLANG_BINARIES=OFF", "-DSPIRV_SKIP_EXECUTABLES=ON",
                       "-DSPIRV_TOOLS_BUILD_STATIC=ON", target="shaderc_combined")
        lib, = b.rglob("libshaderc_combined.a")
        self.save(lib, "Libshaderc_combined")
        shutil.copytree(src / "libshaderc/include", self.prefix / "include", dirs_exist_ok=True)


    def pc(self, name, version, libs, cflags=""):
        p = self.prefix / "lib/pkgconfig"
        p.mkdir(exist_ok=True, parents=True)
        (p / (name + ".pc")).write_text(
            f"Name: {name}\nDescription: {name}\nVersion: {version}\nLibs: -L{self.prefix}/lib {libs}\n"
            f"Cflags: -I{self.prefix}/include {cflags}\n")

    def meson(self, src, *options):
        cross = self.work / "cross.ini"
        cpu = {"arm64": "aarch64", "x86_64": "x86_64"}[self.arch]
        flags = ["-target", self.target, "-isysroot", self.sdk, "-fPIC"]
        if self.platform != "macos":
            flags.append("-fno-common")
        cross.write_text(f"""[binaries]
c = 'clang'
cpp = 'clang++'
objc = 'clang'
objcpp = 'clang++'
ar = 'ar'
strip = 'strip'
pkg-config = 'pkg-config'
[properties]
needs_exe_wrapper = true
pkg_config_libdir = '{self.prefix}/lib/pkgconfig'
[host_machine]
system = 'darwin'
cpu_family = '{cpu}'
cpu = '{cpu}'
endian = 'little'
[built-in options]
""" + "".join(f"{lang}{opt}_args = {flags!r}\n" for lang in ("c", "cpp", "objc", "objcpp") for opt in ("", "_link")))
        self.record["cross"] = cross.read_text()
        self.record["meson"] = output("meson", "--version")
        b = self.work / "mbuild"
        self.run("meson", "setup", b, src, "--cross-file", cross, "--prefix", self.prefix,
                 "--libdir=lib", "--buildtype=release", "--default-library=static",
                 "--wrap-mode=nodownload", *options)
        self.run("ninja", "-C", b, "-j", self.jobs, "install")
        return b

    def meson_lib(self, dep, lib, name, *options):
        self.meson(self.source(dep), *options)
        self.save(self.prefix / "lib" / ("lib" + lib + ".a"), name)

    def libdav1d(self):
        self.meson_lib("libdav1d", "dav1d", "Libdav1d", "-Denable_asm=false", "-Denable_tests=false",
                       "-Denable_tools=false", "-Denable_examples=false", "-Dxxhash_muxer=disabled")

    def lcms2(self):
        self.meson_lib("lcms2", "lcms2", "lcms2", "-Dtests=disabled", "-Djpeg=disabled", "-Dtiff=disabled")

    def libfribidi(self):
        self.meson_lib("libfribidi", "fribidi", "Libfribidi", "-Ddeprecated=false",
                       "-Ddocs=false", "-Dbin=false", "-Dtests=false")

    def libharfbuzz(self):
        self.pc("zlib", "1.2.12", "-lz")
        self.meson_lib("libharfbuzz", "harfbuzz", "Libharfbuzz", "-Dglib=disabled",
                       "-Dfreetype=disabled", "-Ddocs=disabled", "-Dtests=disabled",
                       "-Dutilities=disabled", "-Dsubset=disabled")

    def libfreetype(self):
        self.pc("zlib", "1.2.12", "-lz")
        self.meson_lib("libfreetype", "freetype", "Libfreetype", "-Dzlib=enabled",
                       "-Dharfbuzz=disabled", "-Dbzip2=disabled", "-Dmmap=disabled",
                       "-Dpng=disabled", "-Dbrotli=disabled")

    def libunibreak(self):
        src = self.source("libunibreak") / "src"
        # Compile exactly the translation units listed by upstream.
        files = (src / "Makefile.am").read_text().split("libunibreak_la_SOURCES =")[1].split("\n\n")[0]
        units = [s for s in files.split() if s.endswith(".c")]
        if len(units) != 9:
            raise ValueError("Check libunibreak source list")
        self.run("clang", "-O3", "-fPIC", "-target", self.target, "-isysroot", self.sdk, "-c", *units, cwd=src)
        (self.prefix / "lib").mkdir(exist_ok=True)
        (self.prefix / "include").mkdir(exist_ok=True)
        for header in src.glob("*.h"):
            shutil.copyfile(header, self.prefix / "include" / header.name)
        lib = self.prefix / "lib/libunibreak.a"
        self.run("xcrun", "libtool", "-static", "-o", lib, *sorted(src.glob("*.o")))
        self.pc("libunibreak", "6.1", "-lunibreak")
        self.save(lib, "Libunibreak")

    def libass(self):
        self.meson_lib("libass", "ass", "Libass", "-Dlibunibreak=enabled", "-Dcoretext=enabled",
                       "-Dfontconfig=disabled", "-Ddirectwrite=disabled", "-Dasm=disabled",
                       "-Dcheckasm=disabled", "-Dtest=disabled", "-Dprofile=disabled",
                       "-Dcompare=disabled", "-Dfuzz=disabled")

    def libuchardet(self):
        b = self.cmake(self.source("libuchardet"), "-DBUILD_BINARY=0", target="libuchardet")
        lib, = b.rglob("libuchardet.a")
        self.save(lib, "Libuchardet")

    def libbluray(self):
        src = self.source("libbluray")
        recipe = self.sources.parent / "Recipes/libbluray-build.tar.gz"
        pin = json.loads(INDEX.with_name("recipes.json").read_text())["repositories"]["libbluray-build"]
        if digest(recipe) != pin["sha256"]:
            raise ValueError("Check libbluray recipe")
        self.record["patches"] = pin["sha256"]
        with tarfile.open(recipe) as tar:
            tar.extractall(self.work / "patches", filter="data")
        for patch in sorted((self.work / "patches").rglob("*.patch")):
            self.run("patch", "-p1", "-i", patch, cwd=src)
        self.pc("libxml-2.0", "2.9.4", "-lxml2", "-I" + self.sdk + "/usr/include/libxml2")
        self.meson(src, "-Denable_docs=false", "-Denable_tools=false", "-Denable_devtools=false",
                   "-Denable_examples=false", "-Dbdj_jar=disabled", "-Djava9=false", "-Dembed_udfread=true",
                   "-Dfontconfig=disabled", "-Dfreetype=enabled", "-Dlibxml2=enabled")
        self.save(self.prefix / "lib/libbluray.a", "Libbluray")


    def configure(self, src, *options, **env):
        host = ("aarch64" if self.arch == "arm64" else self.arch) + "-apple-darwin"
        flags = f"-target {self.target} -isysroot {self.sdk}"
        tools = dict(CC="clang " + flags, CXX="clang++ " + flags, CC_FOR_BUILD="/usr/bin/clang",
                     CFLAGS="-O3 -fPIC", CPPFLAGS="-I" + str(self.prefix / "include"),
                     LDFLAGS="-L" + str(self.prefix / "lib"), AR="ar", RANLIB="ranlib", NM="nm",
                     **env)
        self.run("./configure", "--host=" + host, "--build=arm64-apple-darwin",
                 "--enable-static", "--disable-shared", "--prefix=" + str(self.prefix),
                 *options, cwd=src, **tools)

    def gmp(self):
        src = self.source("gmp")
        self.configure(src, "--disable-maintainer-mode", "--disable-assembly", "--with-pic",
                       "--disable-fast-install", ABI="64")
        self.run("make", "-j" + self.jobs, "SUBDIRS=mpn mpz mpq mpf printf scanf rand", "all", cwd=src)
        self.run("make", "install-libLTLIBRARIES", "install-nodist_includeexecHEADERS", cwd=src)
        self.pc("gmp", "6.2.1", "-lgmp")
        self.save(self.prefix / "lib/libgmp.a", "gmp")

    def nettle(self):
        src = self.source("nettle")
        self.run("sh", ".bootstrap", cwd=src)
        self.configure(src, "--disable-assembler", "--disable-openssl", "--disable-gcov",
                       "--disable-documentation", "--enable-pic", "--disable-dependency-tracking")
        self.run("make", "-j" + self.jobs, "libnettle.a", "libhogweed.a", cwd=src)
        self.run("make", "install-headers", "install-static", "install-pkgconfig", cwd=src)
        for lib in ("nettle", "hogweed"):
            self.save(self.prefix / ("lib/lib" + lib + ".a"), lib)

    def gnutls(self):
        # GnuTLS 3.8.14 no longer bundles libtasn1. Build only its LGPL C library.
        asn = self.source("libtasn1")
        self.configure(asn, "--disable-doc", "--disable-dependency-tracking", "--with-pic")
        self.run("make", "-j" + self.jobs, "-C", "lib", cwd=asn)
        asn_lib = asn / "lib/.libs"
        src = self.source("gnutls")
        arm = src / "lib/accelerated/aarch64/Makefile.in"
        arm.write_text(arm.read_text().replace("AM_CCASFLAGS =", "#AM_CCASFLAGS="))
        self.configure(src, "--with-included-unistring", "--without-brotli",
                       "--without-idn", "--without-p11-kit", "--without-zlib", "--without-zstd",
                       "--enable-hardware-acceleration", "--disable-openssl-compatibility",
                       "--disable-code-coverage", "--disable-doc", "--disable-maintainer-mode",
                       "--disable-manpages", "--disable-nls", "--disable-rpath", "--disable-tests",
                       "--disable-tools", "--disable-full-test-suite", "--with-pic", "--disable-fast-install",
                       "--disable-dependency-tracking", LIBS="-lhogweed -lnettle -lgmp",
                       LIBTASN1_CFLAGS="-I" + str(asn / "lib/includes"),
                       LIBTASN1_LIBS="-L" + str(asn_lib) + " -ltasn1")
        self.run("make", "-j" + self.jobs, "-C", "gl", cwd=src)
        self.run("make", "-j" + self.jobs, "-C", "lib", cwd=src)
        # Keep the existing link slot and let the linker select individual objects.
        combined = self.work / "gnutls.a"
        self.run("xcrun", "libtool", "-static", "-o", combined,
                 src / "lib/.libs/libgnutls.a", asn_lib / "libtasn1.a")
        self.save(combined, "gnutls")

    def openssl(self):
        src = self.source("openssl")
        osname = "darwin64-" + self.arch + "-cc"
        flags = f"-target {self.target} -isysroot {self.sdk}"
        if self.platform == "tvos":
            flags += " -DHAVE_FORK=0"
        self.run("perl", "Configure", osname, "--prefix=" + str(self.prefix),
                 "no-async", "no-shared", "no-dso", "no-engine", "no-tests",
                 cwd=src, CC="clang", CFLAGS=flags)
        self.run("make", "-j" + self.jobs, "build_libs", cwd=src)
        for name in ("ssl", "crypto"):
            self.save(src / ("lib" + name + ".a"), "Lib" + name)


    def libdovi(self):
        src = self.source("libdovi") / "dolby_vision"
        tool = self.base / "tools/rust/bin"
        triplet = {"macos": "darwin", "ios": "ios", "tvos": "tvos"}[self.platform]
        target = self.arch.replace("arm64", "aarch64") + "-apple-" + triplet
        self.record["compiler"] = output(tool / "rustc", "-vV")
        if native_rust.COMPILER not in self.record["compiler"]:
            raise ValueError("Check the Rust toolchain")
        self.record["cargoLock"] = digest(src / "Cargo.lock")
        pins = native_rust.pins(self.base, src)
        home = self.base / "cargo"
        env = dict(PATH=str(tool) + ":" + self.env["PATH"], CARGO_HOME=str(home),
                   CARGO_INCREMENTAL="0", RUSTFLAGS="-Cpanic=abort", SDKROOT=self.sdk,
                   CARGO_TARGET_DIR=str(self.work / "target"), CARGO_PROFILE_RELEASE_DEBUG="0")
        # cargo-c's staticlib profile. Cargo checks the upstream lock before compiling.
        self.run(tool / "cargo", "rustc", "--lib", "--release", "--locked", "--jobs", self.jobs,
                 "--features=capi", "--crate-type=staticlib", "-Zbuild-std=std,panic_abort",
                 "--target", target, cwd=src, **env)
        self.save(self.work / "target" / target / "release/libdolby_vision.a", "Libdovi")
        self.record["registry"] = {p.name: digest(native_rust.checked(p, pins[p.name]))
                                   for p in (home / "registry/cache").glob("*/*.crate")}
        header = self.base / "tools/rpu_parser.h"
        self.record["referenceHeader"] = digest(native_rust.checked(header, native_rust.HEADER))
        dst = self.prefix / "include/libdovi"
        dst.mkdir(exist_ok=True, parents=True)
        shutil.copyfile(header, dst / header.name)
        self.pc("dovi", "3.3.2", "-ldovi")

    def libplacebo(self):
        src = self.source("libplacebo")
        for dep, target in [("pl-vulkan-headers", "Vulkan-Headers"), ("pl-fast_float", "fast_float"),
                            ("pl-glad", "glad"), ("pl-jinja", "jinja"), ("pl-markupsafe", "markupsafe")]:
            self.source(dep, src / "3rdparty" / target)
        for lib, name, file in [("shaderc", "Libshaderc_combined", "libshaderc_combined.a"),
                                ("dovi", "Libdovi", "libdovi.a"), ("vulkan", "MoltenVK", "libMoltenVK.a")]:
            orig = self.base / "replace" / self.key / (name + ".a")
            shutil.copyfile(orig, self.prefix / "lib" / file)
        self.pc("shaderc", "2026.1", "-lshaderc_combined -lc++")
        self.pc("vulkan", "1.4.2", "-lMoltenVK", "-I" + str(src / "3rdparty/Vulkan-Headers/include"))
        self.meson(src, "-Dopengl=enabled", "-Dvulkan=enabled", "-Dshaderc=enabled",
                   "-Dlcms=enabled", "-Dxxhash=disabled", "-Dunwind=disabled", "-Dglslang=disabled",
                   "-Dd3d11=disabled", "-Ddemos=false", "-Dtests=false", "-Ddovi=enabled", "-Dlibdovi=enabled")
        self.save(self.prefix / "lib/libplacebo.a", "Libplacebo")

    def vulkan(self):
        src = self.source("vulkan")
        # Replace network-based CMake project population with the locked external revisions.
        for short, dirname in (("spirv-cross", "SPIRV-Cross"), ("spirv-tools", "SPIRV-Tools"),
                               ("spirv-headers", "SPIRV-Headers"), ("vulkan-headers", "Vulkan-Headers"),
                               ("cereal", "cereal")):
            self.source("mvk-" + short, src / "deps" / dirname)
        (src / "CMakeLists.txt").write_text("""
cmake_minimum_required(VERSION 3.22)
project(KaterMoltenVK VERSION 1.4.2 LANGUAGES C CXX OBJC OBJCXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_OBJCXX_STANDARD 17)
set(CMAKE_CXX_VISIBILITY_PRESET hidden)
set(CMAKE_OBJCXX_VISIBILITY_PRESET hidden)
set(CMAKE_VISIBILITY_INLINES_HIDDEN ON)
add_compile_options(-fvisibility=hidden -O2 -Wno-deprecated-declarations -Wno-vla-cxx-extension)
set(SPIRV_SKIP_TESTS ON CACHE BOOL "")
set(SPIRV_SKIP_EXECUTABLES ON CACHE BOOL "")
set(SPIRV_TOOLS_BUILD_STATIC ON CACHE BOOL "")
set(SPIRV_WERROR OFF CACHE BOOL "")
set(SPIRV-Headers_SOURCE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/deps/SPIRV-Headers" CACHE PATH "")
add_subdirectory(deps/SPIRV-Tools EXCLUDE_FROM_ALL)
foreach(option CLI ENABLE_TESTS ENABLE_HLSL ENABLE_CPP ENABLE_C_API ENABLE_UTIL)
    set(SPIRV_CROSS_${option} OFF CACHE BOOL "")
endforeach()
set(SPIRV_CROSS_NAMESPACE_OVERRIDE MVK_spirv_cross CACHE STRING "")
add_subdirectory(deps/SPIRV-Cross EXCLUDE_FROM_ALL)
set(MVK_GIT_REV db66022459ffb663aa2b50f6b018bc2e124f5edf)
configure_file(Templates/cmake/mvkGitRevDerived.h.in mvkGitRevDerived.h)
file(GLOB_RECURSE SRC MoltenVK/MoltenVK/*.mm MoltenVK/MoltenVK/*.m MoltenVK/MoltenVK/*.cpp
     MoltenVK/MoltenVK/*.c Common/*.mm MoltenVKShaderConverter/MoltenVKShaderConverter/*.cpp
     MoltenVKShaderConverter/MoltenVKShaderConverter/*.mm)
add_library(MoltenVK STATIC ${SRC})
target_compile_definitions(MoltenVK PRIVATE SPIRV_CROSS_NAMESPACE_OVERRIDE=MVK_spirv_cross
   MVK_FRAMEWORK_VERSION=1.4.2 MVK_USE_METAL_PRIVATE_API=0)
target_include_directories(MoltenVK PRIVATE MoltenVK/include Common MoltenVKShaderConverter
    deps/cereal/include deps/Vulkan-Headers/include deps/SPIRV-Headers/include
    deps/SPIRV-Cross deps/SPIRV-Tools/include ${CMAKE_CURRENT_BINARY_DIR})
foreach(dir API Commands GPUObjects Layers OS Utility Vulkan)
    target_include_directories(MoltenVK PRIVATE MoltenVK/MoltenVK/${dir})
endforeach()
add_custom_target(merged DEPENDS MoltenVK spirv-cross-msl spirv-cross-glsl
                  spirv-cross-reflect spirv-cross-core SPIRV-Tools-static)
""")
        b = self.cmake(src, target="merged")
        inputs = []
        for name in ("MoltenVK", "spirv-cross-msl", "spirv-cross-reflect",
                     "spirv-cross-glsl", "spirv-cross-core", "SPIRV-Tools"):
            lib, = b.rglob("lib" + name + ".a")
            inputs.append(lib)
        # Match the single prelinked static object in the Apple project.
        obj = b / "combined.o"
        self.run("clang++", "-target", self.target, "-isysroot", self.sdk, "-nostdlib",
                 "-Wl,-r", "-Wl,-force_load," + str(inputs[0]), *inputs[1:], "-o", obj)
        lib = b / "combined.a"
        self.run("xcrun", "libtool", "-static", "-o", lib, obj)
        self.save(lib, "MoltenVK")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dest", type=Path)
    parser.add_argument("sources", type=Path)
    parser.add_argument("components", nargs="+", choices=(*COMPONENTS, "all"))
    parser.add_argument("--key", action="append", choices=KEYS)
    parser.add_argument("--jobs", type=int, default=4)
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    base = args.dest.resolve()
    base.mkdir(exist_ok=True, parents=True)
    if "all" in args.components and len(args.components) != 1:
        parser.error("Use 'all' alone")
    recipe = base / "recipes" / (RECIPE_HASH + ".py")
    recipe.parent.mkdir(exist_ok=True)
    recipe.write_bytes(RECIPE)
    for name in COMPONENTS if args.components == ["all"] else args.components:
        for key in args.key or KEYS:
            print("Building", name, key, flush=True)
            with tempfile.TemporaryDirectory(dir=base) as tmp:
                job = Build(base, args.sources.resolve(), key, Path(tmp), args.jobs)
                getattr(job, name)()
                record = base / "records" / key / (name + ".json")
                record.parent.mkdir(parents=True, exist_ok=True)
                job.record["python"] = sys.version
                job.record["nativeRustSHA256"] = digest(Path(native_rust.__file__))
                record.write_text(json.dumps(job.record, indent=2) + "\n")


if __name__ == "__main__":
    os.umask(0o077)
    main()
