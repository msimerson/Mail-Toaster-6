#!/usr/bin/env bats
# Functional tests for provision/bsd_cache.sh

setup_file() {
  load helper
  export STAGE_MNT="$BATS_FILE_TMPDIR/stage"
  export ZFS_DATA_MNT="$BATS_FILE_TMPDIR/data"
  export ZFS_JAIL_MNT="$BATS_FILE_TMPDIR/jails"
  mkdir -p "$STAGE_MNT"
  provision_run bsd_cache
}

setup() {
  load helper
  CACHE_CONF="$BATS_FILE_TMPDIR/data/bsd_cache/etc/nginx/server.d/_cache.conf"
}

@test "bsd_cache - nginx caches into /data/cache" {
  run cat "$CACHE_CONF"
  assert_line --regexp '^proxy_cache_path /data/cache .*keys_zone=bsd_cache:'
}

@test "bsd_cache - an unreachable upstream address fails over within seconds" {
  run cat "$CACHE_CONF"
  assert_line 'proxy_connect_timeout 3s;'
}
