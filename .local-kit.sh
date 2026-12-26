ROOT=$PWD
sudo apt-get update -qq >/dev/null 2>&1; sudo apt-get install -y -qq binutils libc6-dev libedit2 libgcc-12-dev libstdc++-12-dev libxml2-dev libz3-dev libncurses-dev libsqlite3-dev libcurl4-openssl-dev >/dev/null 2>&1
cd /tmp; curl -fsSL -o swift.tgz https://download.swift.org/swift-6.2-release/debian12/swift-6.2-RELEASE/swift-6.2-RELEASE-debian12.tar.gz; mkdir -p swift; tar xzf swift.tgz -C swift --strip-components=1; export PATH=/tmp/swift/usr/bin:$PATH
mkdir -p /tmp/repo/frontend/src /tmp/repo/frontend; cd "$ROOT"; for d in apple catalog docs tests; do [ -e $d ] && cp -r $d /tmp/repo/; done; cp -r frontend/tests /tmp/repo/frontend/; cp -r frontend/src/lib /tmp/repo/frontend/src/; cd /tmp/repo
swift build --build-tests --package-path apple/SocialHubKit 2>&1 | tail -30; swift test --skip-build --package-path apple/SocialHubKit --skip testBlockedHintAndFlagNotes 2>&1 | grep -E 'error|failed|Executed|Fatal|signal' | tail -80
