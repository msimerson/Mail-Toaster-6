#!/usr/bin/env bats
# Functional tests for provision/base.sh

setup() {
  load helper

  export BASE_MNT="$BATS_TEST_TMPDIR/base"
  mkdir -p "$BASE_MNT/etc"

  provision_fns base assure_jail_nic

  pkg() { echo "$*" >> "$BATS_TEST_TMPDIR/pkg.args"; }
  freebsd-update() { echo "$*" >> "$BATS_TEST_TMPDIR/freebsd-update.args"; }
}

_pkgbase_base() {
  mkdir -p "$BASE_MNT/usr/local/etc/pkg/repos"
  : > "$BASE_MNT/usr/local/etc/pkg/repos/FreeBSD-base.conf"
}

@test "freebsd_update upgrades a pkgbase base from the host, only FreeBSD-base" {
  _pkgbase_base
  export TOASTER_BASE_METHOD=pkgbase

  run freebsd_update
  assert_success

  run cat "$BATS_TEST_TMPDIR/pkg.args"
  assert_output --partial "--rootdir $BASE_MNT"
  assert_output --partial "--repo-conf-dir $BASE_MNT/usr/local/etc/pkg/repos"
  assert_output --partial "upgrade -y --repository FreeBSD-base"
  [ ! -e "$BATS_TEST_TMPDIR/freebsd-update.args" ]
}

@test "freebsd_update upgrades a pkgbase base whatever TOASTER_BASE_METHOD says now" {
  _pkgbase_base
  export TOASTER_BASE_METHOD=fetch

  run freebsd_update
  assert_success

  run cat "$BATS_TEST_TMPDIR/pkg.args"
  assert_output --partial "--repository FreeBSD-base"
  [ ! -e "$BATS_TEST_TMPDIR/freebsd-update.args" ]
}

@test "freebsd_update stops provisioning when the base upgrade fails" {
  _pkgbase_base
  export TOASTER_BASE_METHOD=pkgbase
  pkg() { return 1; }

  run freebsd_update
  assert_failure
}

@test "freebsd_update leaves a base without the FreeBSD-base repo to freebsd-update" {
  export TOASTER_BASE_METHOD=fetch
  printf 'Components src world\n' > "$BASE_MNT/etc/freebsd-update.conf"
  chroot() { echo "15.1-RELEASE-p8"; }

  run freebsd_update
  assert_success
  [ ! -e "$BATS_TEST_TMPDIR/pkg.args" ]
}
