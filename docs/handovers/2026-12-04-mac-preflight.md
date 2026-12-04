# TestFlight build Mac disk recovery

Marco's standing instruction from 4 December 2026 assigns disk cleanup to the release agent.
Never ask Marco to free disk space. Use Tailscale and the existing shared Xcode lock.

The queue runs the release preflight before each build. Below 30 GiB available, the preflight
tries to reach 40 GiB with the cleanup allowlist. It must see at least 10 GiB available before
building. The cleanup can remove old DerivedData, device support, tool caches, generated build
output and older Xcode archives. Keep the newest archive for each app and platform. Preserve
personal files, active builds and unsaved work.

The preflight can run `xcrun simctl delete unavailable`. If still below the minimum, it removes
deletable simulator runtime images with no active devices, starting with the least recently used.
Preserve the iOS and watchOS runtimes matching the selected Xcode SDK versions. Xcode 26.6 needed
the iOS 26.5 runtime to resolve the generic iOS archive destination. If that runtime is missing,
install it under the same lock with `xcodebuild -downloadPlatform iOS -buildVersion 26.5`.
The queue skips Apple tests.

If cleanup falls short, read `apple/build/preflight/free-space.log` and the queue log. Use the same
allowlist and Xcode lock to recover more space and rerun. Check other jobs and device state before
touching simulator runtimes. After processing, confirm the iOS build (iPhone and iPad) and macOS
build are available to testers before sending the single release push.
