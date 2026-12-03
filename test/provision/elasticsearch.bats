#!/usr/bin/env bats

setup() {
  load helper

  export STAGE_MNT="$BATS_TEST_TMPDIR/stage"
  export ZFS_JAIL_MNT="$BATS_TEST_TMPDIR/jails"
  export JAIL_ORDERED_LIST="syslog elasticsearch"

  PKG_ETC="$STAGE_MNT/usr/local/etc/elasticsearch"
  DATA_ETC="$STAGE_MNT/data/etc"
  mkdir -p "$PKG_ETC" "$DATA_ETC"
  touch "$PKG_ETC/elasticsearch.yml" "$PKG_ETC/log4j2.properties"
  cat > "$PKG_ETC/jvm.options" <<'EO_JVM'
-XX:+UseG1GC
-Des.nativelibs.path=/usr/local/lib
-Dorg.elasticsearch.nativeaccess.enableVectorLibrary=false
EO_JVM

  provision_fns elasticsearch
}

@test "elasticsearch - runs on the JDK the package depends on" {
  stage_pkg_install() { echo "$*" >> "$BATS_TEST_TMPDIR/calls"; }
  stage_sysrc() { echo "$*" >> "$BATS_TEST_TMPDIR/calls"; }
  mkdir -p "$STAGE_MNT/usr/local/www/kibana8"
  install_elasticsearch8
  run grep -E 'openjdk|java_home' "$BATS_TEST_TMPDIR/calls"
  assert_failure
}

@test "elasticsearch - the enrollment token uses the package's JDK" {
  unset ES_JAVA_HOME
  start_elasticsearch
  [ -z "${ES_JAVA_HOME:-}" ]
}

@test "elasticsearch - a kept jvm.options gains the native library options" {
  printf -- '-XX:+UseG1GC\n-Xms8g\n' > "$DATA_ETC/jvm.options"
  configure_elasticsearch
  run cat "$DATA_ETC/jvm.options"
  assert_output "$(printf -- '-XX:+UseG1GC\n-Xms8g\n-Des.nativelibs.path=/usr/local/lib\n-Dorg.elasticsearch.nativeaccess.enableVectorLibrary=false')"
}

@test "elasticsearch - native library options the admin set are kept" {
  printf -- '-Des.nativelibs.path=/opt/lib\n-Dorg.elasticsearch.nativeaccess.enableVectorLibrary=true\n' > "$DATA_ETC/jvm.options"
  configure_elasticsearch
  run cat "$DATA_ETC/jvm.options"
  assert_output "$(printf -- '-Des.nativelibs.path=/opt/lib\n-Dorg.elasticsearch.nativeaccess.enableVectorLibrary=true')"
}

@test "elasticsearch - an option the package omits is not added" {
  printf -- '-XX:+UseG1GC\n' > "$PKG_ETC/jvm.options"
  printf -- '-Xms8g\n' > "$DATA_ETC/jvm.options"
  ( set -e; configure_elasticsearch )
  run cat "$DATA_ETC/jvm.options"
  assert_output -- '-Xms8g'
}
