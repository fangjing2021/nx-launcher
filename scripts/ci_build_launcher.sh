#!/bin/bash
set -euo pipefail

echo "=== 1. Configure Xcode (26/27+ SDK) ==="
ls -d /Applications/Xcode*.app 2>/dev/null || true
XCODE_APP=""
if [ -d "/Applications/Xcode.app/Contents/Developer" ]; then
  XCODE_APP="/Applications/Xcode.app"
else
  for pat in "/Applications/Xcode_27"*.app "/Applications/Xcode_26"*.app; do
    matches=( $pat )
    for m in "${matches[@]}"; do
      if [ -d "$m/Contents/Developer" ]; then
        XCODE_APP="$m"
      fi
    done
    [ -n "$XCODE_APP" ] && break
  done
fi
if [ -n "$XCODE_APP" ]; then
  echo "Using Xcode: $XCODE_APP"
  sudo xcode-select -s "$XCODE_APP/Contents/Developer"
fi
xcodebuild -version
sudo xcodebuild -runFirstLaunch || true
IOS_PLATFORM_READY=false
for attempt in 1 2 3 4 5; do
  echo "Ensuring iOS platform is installed (attempt $attempt)..."
  if sudo xcodebuild -downloadPlatform iOS; then
    echo "iOS platform ready."
    IOS_PLATFORM_READY=true
    break
  fi
  sleep 5
done
if [ "$IOS_PLATFORM_READY" = false ]; then
  echo "::error::Failed to install iOS platform via xcodebuild after 5 attempts." >&2
  exit 1
fi
if ! xcrun -sdk iphoneos metal --version >/dev/null 2>&1; then
  for attempt in 1 2 3; do
    echo "Downloading MetalToolchain (attempt $attempt)..."
    if sudo xcodebuild -downloadComponent MetalToolchain; then
      echo "MetalToolchain download succeeded."
      break
    fi
    sleep 5
  done
fi
xcrun --sdk iphoneos --show-sdk-version
xcrun -sdk iphoneos metal --version

echo "=== 2. Install .NET 10 Runtime ==="
curl -sSL https://dot.net/v1/dotnet-install.sh | bash -s -- --channel 10.0 || true
if ! command -v dotnet > /dev/null || ! dotnet --list-runtimes | grep -q "Microsoft.NETCore.App 10."; then
  echo "Installing via brew cask dotnet-sdk..."
  brew install --cask dotnet-sdk || true
fi
export PATH="$HOME/.dotnet:$PATH"
export DOTNET_ROOT="$HOME/.dotnet"
dotnet --info || true

echo "=== 3. Install Build Tools ==="
brew install xcodegen zstd
pip3 install --break-system-packages fonttools capstone lz4 pillow

unpack_tar() {
  local base="$1" dst="$2"
  mkdir -p "$dst"
  if [ -f "$base" ]; then
    tar -xzf "$base" -C "$dst"
  elif ls "${base}".* >/dev/null 2>&1; then
    cat "${base}".* | tar -xzf - -C "$dst"
  else
    echo "ERROR: Missing archive $base (or ${base}.*)" >&2
    exit 1
  fi
}

echo "=== 4. Unpack Preprocessed Assets for All 6 Games ==="
# Program 0: Kirby and the Forgotten Land (01004D300C5AE000)
G0="build/games/01004D300C5AE000"
mkdir -p "$G0/romfs/mov/EventMovie"
unpack_tar build_inputs/kirby_patched.tar.gz "$G0/patched"
unpack_tar build_inputs/kirby_shpkg.tar.gz "$G0/shpkg"
touch "$G0/romfs/mov/EventMovie/Ending.webm"
cp build_inputs/control.nacp "$G0/control.nacp"
cp build_inputs/icon.jpg "$G0/icon.jpg"

# Program 1: Super Mario Party Jamboree (0100965017338000)
G1="build/games/0100965017338000"
mkdir -p "$G1/romfs"
unpack_tar build_inputs/jamboree_patched.tar.gz "$G1/patched"
unpack_tar build_inputs/jamboree_shpkg.tar.gz "$G1/shpkg"
touch "$G1/romfs/boot.nbinit"
cp build_inputs/jamboree_control.nacp "$G1/control.nacp"
cp build_inputs/jamboree_icon.jpg "$G1/icon.jpg"

# Program 2: The Legend of Zelda: Breath of the Wild (01007EF00011E000)
G2="build/games/01007EF00011E000"
mkdir -p "$G2/romfs/Pack"
unpack_tar build_inputs/botw_patched.tar.gz "$G2/patched"
unpack_tar build_inputs/botw_shpkg.tar.gz "$G2/shpkg"
touch "$G2/romfs/Pack/Bootup_Graphics.pack"
cp build_inputs/botw_control.nacp "$G2/control.nacp"
cp build_inputs/botw_icon.jpg "$G2/icon.jpg"

# Program 3: Super Mario Odyssey (0100000000010000)
G3="build/games/0100000000010000"
mkdir -p "$G3/romfs/SoundData"
unpack_tar build_inputs/odyssey_patched.tar.gz "$G3/patched"
unpack_tar build_inputs/odyssey_shpkg.tar.gz "$G3/shpkg"
touch "$G3/romfs/SoundData/SeResourceStd2nd.aras"
cp build_inputs/odyssey_control.nacp "$G3/control.nacp"
cp build_inputs/odyssey_icon.jpg "$G3/icon.jpg"

# Program 4: Mario + Rabbids Sparks of Hope (0100317013770000)
G4="build/games/0100317013770000"
mkdir -p "$G4/romfs/moria/sdf/nx/data"
unpack_tar build_inputs/rabbids_patched.tar.gz "$G4/patched"
unpack_tar build_inputs/rabbids_shpkg.tar.gz "$G4/shpkg"
touch "$G4/romfs/moria/sdf/nx/data/sdf_A_0000.sdfdata"
cp build_inputs/rabbids_control.nacp "$G4/control.nacp"
cp build_inputs/rabbids_icon.jpg "$G4/icon.jpg"

# Program 5: Mario Kart 8 Deluxe (0100152000022000)
G5="build/games/0100152000022000"
mkdir -p "$G5/romfs/UI/cmn/movie"
unpack_tar build_inputs/mk8d_patched.tar.gz "$G5/patched"
unpack_tar build_inputs/mk8d_shpkg.tar.gz "$G5/shpkg"
touch "$G5/romfs/UI/cmn/movie/StaffCredits.mp4"
cp build_inputs/mk8d_control.nacp "$G5/control.nacp"
cp build_inputs/mk8d_icon.jpg "$G5/icon.jpg"

echo "=== 5. Update Tool Lock & Shader Chain Header ==="
python3 dm/gfx/tools/tool_lock.py --update-lock
python3 dm/gfx/tools/dmsh_chain.py --header
CHAIN=$(sed -n 's/^#define DMSH_CHAIN "\(.*\)"/\1/p' dm/gfx/nvn/dmsh_chain.h)
echo "Shader chain: $CHAIN"

echo "=== 6. Compile or Restore iOS Metal Shader Tables ==="
export DMSH_TARGETS="ios"
export J="4"
if [ -f "build_inputs/shader_tables_prebuilt.tar.gz" ]; then
  mkdir -p build/prebuilt_tables
  tar -xzf build_inputs/shader_tables_prebuilt.tar.gz -C build/prebuilt_tables
fi
UNCACHED_GAMES=""
for TID in 01004D300C5AE000 0100965017338000 01007EF00011E000 0100000000010000 0100317013770000 0100152000022000; do
  mkdir -p "build/games/$TID/msl_ios" "build/games/$TID/shcache"
  IN=$(DM_GAME="$TID" python3 dm/gfx/tools/dmsh_chain.py --inputs)
  if [ -f "build/games/$TID/msl_ios/b-$CHAIN.img" ] && \
     [ -f "dm/games/$TID/c1_full.tsv" ] && \
     head -1 "dm/games/$TID/c1_full.tsv" 2>/dev/null | grep -q "^# chain b-$CHAIN inputs $IN "; then
    echo "Actions cache hit for $TID ($CHAIN / $IN); skipping dmsh_build.py"
    continue
  fi
  if [ -z "${EXPORT_SHADER_PACKS:-}" ] && \
     [ -f "build/prebuilt_tables/$TID/c1_full.tsv" ] && \
     head -1 "build/prebuilt_tables/$TID/c1_full.tsv" 2>/dev/null | grep -q "^# chain b-$CHAIN inputs $IN "; then
    cp "build/prebuilt_tables/$TID/c1_full.tsv" "dm/games/$TID/c1_full.tsv"
    if [ -f "build/prebuilt_tables/$TID/cb_extent.tsv" ]; then
      cp "build/prebuilt_tables/$TID/cb_extent.tsv" "dm/games/$TID/cb_extent.tsv"
    fi
    if [ ! -f "build/games/$TID/msl_ios/b-$CHAIN.img" ] && [ ! -d "build/games/$TID/msl_ios/b-$CHAIN" ]; then
      mkdir -p "build/games/$TID/msl_ios/b-$CHAIN"
      printf '# slim launcher prebuilt stamp\ngame\t%s\ninputs\t%s\n' "$TID" "$IN" > "build/games/$TID/msl_ios/b-$CHAIN/inputs.tsv"
      touch "build/games/$TID/msl_ios/b-$CHAIN/0000000000000000_b.metallib"
    fi
    echo "Verified prebuilt shader tables for $TID ($CHAIN / $IN); skipping dmsh_build.py"
    continue
  fi
  echo "--- Building iOS shaders for $TID ---"
  UNCACHED_GAMES="$UNCACHED_GAMES $TID"
  DM_GAME="$TID" IOSOUT="build/games/$TID/msl_ios" \
    python3 dm/gfx/tools/dmsh_build.py "build/games/$TID/shpkg" "build/games/$TID/shcache"
done

echo "=== 7. Export External Shader Pack for Uncached Games ==="
mkdir -p build/shader_packs
for TID in 0100152000022000; do
  if [ -n "${EXPORT_SHADER_PACKS:-}" ] || [[ " $UNCACHED_GAMES " == *" $TID "* ]]; then
    MSL_DIR="build/games/$TID/msl_ios"
    if [ -f "$MSL_DIR/b-$CHAIN.img" ]; then
      tar -czf "build/shader_packs/msl_${TID}.tar.gz" -C "$MSL_DIR" "b-$CHAIN.img"
    else
      tar -czf "build/shader_packs/msl_${TID}.tar.gz" -C "$MSL_DIR" "b-$CHAIN"
    fi
    ls -lh "build/shader_packs/msl_${TID}.tar.gz"
  else
    echo "Skipping shader pack tar for prebuilt/cached $TID (set EXPORT_SHADER_PACKS=1 to force)"
  fi
done

echo "=== 8. Generate PROGRAMS_TSV and games_catalog.json ==="
cat > build/programs.tsv <<EOF
# index	profile	patched	RomFS	iOS shaders	graphics API
0	01004D300C5AE000	$PWD/$G0/patched	$PWD/$G0/romfs	$PWD/$G0/msl_ios	nvn
1	0100965017338000	$PWD/$G1/patched	$PWD/$G1/romfs	$PWD/$G1/msl_ios	nvn
2	01007EF00011E000	$PWD/$G2/patched	$PWD/$G2/romfs	$PWD/$G2/msl_ios	nvn
3	0100000000010000	$PWD/$G3/patched	$PWD/$G3/romfs	$PWD/$G3/msl_ios	nvn
4	0100317013770000	$PWD/$G4/patched	$PWD/$G4/romfs	$PWD/$G4/msl_ios	nvn
5	0100152000022000	$PWD/$G5/patched	$PWD/$G5/romfs	$PWD/$G5/msl_ios	nvn
EOF

cat > build/games_catalog.json <<EOF
{
  "games": [
    {
      "index": 0,
      "title_id": "01004D300C5AE000",
      "name": "Kirby and the Forgotten Land",
      "version": "1.1.0",
      "romfs_marker": "mov/EventMovie/Ending.webm",
      "shader_chain": "$CHAIN",
      "has_dlc": false
    },
    {
      "index": 1,
      "title_id": "0100965017338000",
      "name": "Super Mario Party Jamboree",
      "version": "1.0.0",
      "romfs_marker": "boot.nbinit",
      "shader_chain": "$CHAIN",
      "has_dlc": false
    },
    {
      "index": 2,
      "title_id": "01007EF00011E000",
      "name": "The Legend of Zelda: Breath of the Wild",
      "version": "1.8.2",
      "romfs_marker": "Pack/Bootup_Graphics.pack",
      "shader_chain": "$CHAIN",
      "has_dlc": true
    },
    {
      "index": 3,
      "title_id": "0100000000010000",
      "name": "Super Mario Odyssey",
      "version": "1.4.1",
      "romfs_marker": "SoundData/SeResourceStd2nd.aras",
      "shader_chain": "$CHAIN",
      "has_dlc": false
    },
    {
      "index": 4,
      "title_id": "0100317013770000",
      "name": "Mario + Rabbids Sparks of Hope",
      "version": "1.6.2225577",
      "romfs_marker": "moria/sdf/nx/data/sdf_A_0000.sdfdata",
      "shader_chain": "$CHAIN",
      "has_dlc": true
    },
    {
      "index": 5,
      "title_id": "0100152000022000",
      "name": "Mario Kart 8 Deluxe",
      "version": "3.0.5",
      "romfs_marker": "UI/cmn/movie/StaffCredits.mp4",
      "shader_chain": "$CHAIN",
      "has_dlc": true
    }
  ]
}
EOF

echo "=== 9. Build Slim Multi-Game NXLauncher.ipa ==="
export GAME="01004D300C5AE000"
export W="$PWD/build/launcher-work"
export PATCHED="$PWD/$G0/patched"
export ROMFS="$PWD/$G0/romfs"
export MSL_IOS="$PWD/$G0/msl_ios"
export PROGRAMS_TSV="$PWD/build/programs.tsv"
export DM_HUB_CATALOG="$PWD/build/games_catalog.json"
export DM_COPY_ROMFS="NO"
export DM_COPY_SHADERS="NO"
export DM_PSO_GPUS="none"
export DM_SHOW_FPS="1"
export DM_DISPLAY_NAME="NX Launcher"
export DM_APP_VERSION="2.0.5"
export DM_BUNDLE_ID="org.nxnative.launcher"
export DM_ICON="$PWD/build_inputs/launcher_icon.png"
export CONTROL="$PWD/build_inputs/control.nacp"
bash dm/ios/tools/build_ipa.sh "$PWD/NXLauncher.ipa"

echo "=== 10. Verify Result ==="
ls -lh NXLauncher.ipa build/shader_packs/
echo "Done!"
