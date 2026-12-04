# LS1024A (WD My Cloud Gen 1) kernel port for Linux 7.4

**Never tested on hardware.** It compiles without warnings, and a full NAS release built from it passes all 38
release checks, but it has not booted on a real My Cloud. Try it from RAM first ([docs/KERNEL-7.4.md](../../docs/KERNEL-7.4.md)).

Made on 2026-12-04 from the community port symops/MCG1-6.18 (main `11cc9c25b`, linux-stable v6.18.66), moved
onto **Linux v7.4-rc5** (tag object `c8cbaa094f4f`, commit `fe6ff8d5d675`).

The four patches in this directory, for `git am` (they include binary files: the PFE network firmware and three
prebuilt modules, so plain `patch` cannot apply them):

| patch | what |
|---|---|
| 0001 | the whole port, applied from 6.18.66 with conflicts resolved |
| 0002 | adaptations to kernel APIs that changed between 6.18 and 7.4 |
| 0003 | keeps the board's SPI flash controller off 7.4's new enhanced SPI path |
| 0004 | documentation (`PORT-7.4.md` in the patched tree) |

```sh
git clone --depth 1 --branch v7.4-rc5 https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git linux-7.4
cd linux-7.4
git am --whitespace=nowarn /path/to/kernel/patches-7.4/*.patch
```

One combined patch, if you need it: `git diff --binary v7.4-rc5 HEAD > ls1024a-wdmycloud-linux-v7.4-rc5.patch`
in that tree (apply it with `git apply`).
(The whitespace warnings come from the original PFE driver code and are harmless.)

Verified on 2026-12-04: applied to a clean v7.4-rc5, the series gives a tree identical to the port branch,
ignored files included.

## Moving it to a later kernel

For the final 7.4 (or a 7.4.y stable release), apply the series on v7.4-rc5, then
`git rebase --onto v7.4 v7.4-rc5` (with the v7.4 tag fetched), fix any conflicts, rebuild and check for new
warnings and configuration differences. `PORT-7.4.md` inside the patched tree lists what had to change between
6.18 and 7.4 and how the configuration differs, which is the checklist for the next move.

## Building

```sh
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- ls1024a_defconfig
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- LOCALVERSION= zImage dtbs modules
```

This project builds a complete release with it: `KERNEL_SERIES=7.4 ./build.sh all` (see
[docs/KERNEL-7.4.md](../../docs/KERNEL-7.4.md)). When moving to a later kernel, export the new series here and
update `K74_TAG` in `kernel/build-kernel.sh`.
