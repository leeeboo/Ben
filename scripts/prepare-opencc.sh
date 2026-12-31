#!/bin/bash
# Build the upstream engine and its own dictionaries together. Nothing is
# installed system-wide, and the app does not need Homebrew or a network at run time.
set -euo pipefail
stamp=$(shasum -a 256 < "$0" | cut -d ' ' -f 1)
cd "$(dirname "$0")/.."
version=1.4.2
digest=164c19dc25217c1da98a13384f0ace5fb9fc570e7c2703072ffb715ecbace3e5
url="https://github.com/BYVoid/OpenCC/releases/download/ver.$version/opencc-$version-opencc-src.tar.gz"
output="$PWD/build/OpenCC"
dicts=(CJK_Compatibility_Ideographs STCharacters STPhrases STPhrases_GeneratedFromRegionalPhrases TSCharacters TSCharactersExt TSPhrases)

ready() {
    [[ -f "$output/stamp" && "$(cat "$output/stamp")" == "$stamp" ]] || return 1
    local file
    for file in include/{module.modulemap,opencc.h} lib/{libopencc,libmarisa}.a resources/OpenCC/{s2t,t2s}.json; do
        [[ -s "$output/$file" ]] || return 1
    done
    for file in "${dicts[@]}"; do
        [[ -s "$output/resources/OpenCC/$file.ocd2" ]] || return 1
    done
}
if ready; then exit 0; fi

command -v cmake >/dev/null || { echo "缺少 CMake，请先安装 cmake。" >&2; exit 1; }
mkdir -p build
work=$(mktemp -d "$PWD/build/.opencc.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
curl --fail --location --silent --show-error --retry 2 --proto '=https' "$url" -o "$work/OpenCC.tar.gz"
echo "$digest  $work/OpenCC.tar.gz" | shasum -a 256 -c -
mkdir "$work/src"
tar -xzf "$work/OpenCC.tar.gz" -C "$work/src" --strip-components 1

cmake -S "$work/src" -B "$work/cmake" -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 '-DCMAKE_OSX_ARCHITECTURES=arm64;x86_64' \
    -DBUILD_SHARED_LIBS=OFF -DOPENCC_ENABLE_INSTALL=OFF -DBUILD_OPENCC_JIEBA_PLUGIN=OFF
cmake --build "$work/cmake" --target Dictionaries --parallel 3

stage="$work/stage"
mkdir -p "$stage/include" "$stage/lib" "$stage/resources/OpenCC"
cp "$work/src/src/opencc.h" "$stage/include/"
echo 'module COpenCC [system] { header "opencc.h" export * }' > "$stage/include/module.modulemap"
cp "$work/cmake/src/libopencc.a" "$work/cmake/deps/marisa-0.3.1/libmarisa.a" "$stage/lib/"
cp "$work/src/data/config/"{s2t,t2s}.json "$stage/resources/OpenCC/"
for file in "${dicts[@]}"; do
    cp "$work/cmake/data/$file.ocd2" "$stage/resources/OpenCC/"
done
echo "$stamp" > "$stage/stamp"
if [[ -e "$output" ]]; then mv "$output" "$work/old"; fi
mv "$stage" "$output"
