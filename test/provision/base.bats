#!/usr/bin/env bats
# Functional tests for provision/base.sh

setup() {
  load helper

  export BASE_MNT="$BATS_TEST_TMPDIR/base"
  REPO_DIR="$BASE_MNT/usr/local/etc/pkg/repos"
  CALLS="$BATS_TEST_TMPDIR/calls"
  mkdir -p "$BASE_MNT/etc" "$REPO_DIR"
  : > "$CALLS"

  provision_fns base assure_jail_nic

  PKGBASE_INSTALLED=1
  UPGRADE_STATUS=0
  pkg() {
    case "$*" in
      "--rootdir $BASE_MNT info -e FreeBSD-runtime") return "$PKGBASE_INSTALLED" ;;
    esac
    echo "pkg $*" >> "$CALLS"
    return "$UPGRADE_STATUS"
  }
  configure_pkgbase_repo() { echo "configure_pkgbase_repo $*" >> "$CALLS"; }
  freebsd-update() { echo "freebsd-update $*" >> "$CALLS"; }
  chroot() { echo "15.1-RELEASE-p8"; }
  uname() { case "$1" in -r) echo "15.1-RELEASE-p8" ;; -p) echo amd64 ;; esac; }

  UPGRADE="pkg --rootdir $BASE_MNT --repo-conf-dir $REPO_DIR"
  UPGRADE="$UPGRADE -o ABI=FreeBSD:15:amd64 -o IGNORE_OSVERSION=yes"
  UPGRADE="$UPGRADE upgrade -y --repository FreeBSD-base"
}

_mt6_pkgbase() {
  PKGBASE_INSTALLED=0
  : > "$REPO_DIR/FreeBSD-base.conf"
}

_bsdinstall_pkgbase() {
  PKGBASE_INSTALLED=0
  echo 'FreeBSD-base: { enabled: yes }' > "$REPO_DIR/FreeBSD.conf"
}

_txz_base() {
  printf 'Components src world\n' > "$BASE_MNT/etc/freebsd-update.conf"
}

@test "freebsd_update upgrades only FreeBSD-base, from the host, with the existing repo config" {
  _mt6_pkgbase
  export TOASTER_BASE_METHOD=pkgbase

  run freebsd_update
  assert_success

  run cat "$CALLS"
  assert_output "$UPGRADE"
}

@test "freebsd_update upgrades a pkgbase base whatever TOASTER_BASE_METHOD says now" {
  _mt6_pkgbase
  export TOASTER_BASE_METHOD=fetch

  run freebsd_update
  assert_success

  run cat "$CALLS"
  assert_output "$UPGRADE"
}

@test "freebsd_update configures the repo of a bsdinstall pkgbase base, then upgrades it" {
  _bsdinstall_pkgbase
  export TOASTER_BASE_METHOD=bsdinstall

  run freebsd_update
  assert_success

  run cat "$CALLS"
  assert_output "configure_pkgbase_repo $BASE_MNT
$UPGRADE"
}

@test "freebsd_update stops provisioning when the base upgrade fails" {
  _mt6_pkgbase
  UPGRADE_STATUS=1

  run freebsd_update
  assert_failure
}

# /dev/ptmx is a terminal, which freebsd_update requires
@test "freebsd_update runs freebsd-update on a base without base packages" {
  _txz_base
  export TOASTER_BASE_METHOD=fetch

  run freebsd_update < /dev/ptmx
  assert_success

  run cat "$CALLS"
  assert_output "freebsd-update -b $BASE_MNT --currently-running 15.1-RELEASE-p8 -f $BASE_MNT/etc/freebsd-update.conf fetch install"
  run cat "$BASE_MNT/etc/freebsd-update.conf"
  assert_output "Components world"
}

@test "freebsd_update skips freebsd-update without a tty" {
  _txz_base
  export TOASTER_BASE_METHOD=fetch

  run freebsd_update < /dev/null
  assert_success
  assert_output --partial "No tty"
  [ ! -s "$CALLS" ]
}
