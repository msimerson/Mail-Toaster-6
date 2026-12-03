#!/bin/sh

set -e -u

. mail-toaster.sh

export JAIL_START_EXTRA="enforce_statfs=1 mount.fdescfs mount.procfs"
# shellcheck disable=2016
export JAIL_CONF_EXTRA="
		enforce_statfs = 1;
		mount.fdescfs;
		mount.procfs;"
export JAIL_FSTAB=""

create_data_dirs()
{
	for _dir in etc db log plugins run; do
		local _sub_dir=$STAGE_MNT/data/${_dir}
		if [ ! -d "$_sub_dir" ]; then
			tell_status "creating $_sub_dir"
			mkdir "$_sub_dir"
		fi
		chown 965:965 "$_sub_dir"
	done
}

install_elasticsearch5()
{
	tell_status "installing Elasticsearch"
	stage_pkg_install elasticsearch5 elasticsearch5-x-pack

	create_data_dirs

	tell_status "installing kibana"
	stage_pkg_install kibana5 kibana5-x-pack
}

install_elasticsearch6()
{
	tell_status "installing Elasticsearch"
	stage_pkg_install elasticsearch6

	create_data_dirs

	tell_status "installing kibana"
	stage_pkg_install kibana6

	if [ ! -d "$STAGE_MNT/usr/local/www/kibana6/config" ]; then
		mkdir "$STAGE_MNT/usr/local/www/kibana6/config"
	fi
	touch "$STAGE_MNT/usr/local/www/kibana6/config/kibana.yml"
	chown -R 80:80 "$STAGE_MNT/usr/local/www/kibana6"
}

install_elasticsearch7()
{
	tell_status "installing Elasticsearch"
	stage_pkg_install elasticsearch7 openjdk11
	stage_sysrc elasticsearch_java_home=/usr/local/openjdk11

	create_data_dirs

	tell_status "installing kibana"
	stage_pkg_install kibana7

	if [ ! -d "$STAGE_MNT/usr/local/www/kibana7/config" ]; then
		mkdir "$STAGE_MNT/usr/local/www/kibana7/config"
	fi
	touch "$STAGE_MNT/usr/local/www/kibana7/config/kibana.yml"
	chown -R 80:80 "$STAGE_MNT/usr/local/www/kibana7"
}

install_elasticsearch8()
{
	tell_status "installing Elasticsearch"
	stage_pkg_install elasticsearch8

	create_data_dirs

	tell_status "installing kibana"
	stage_pkg_install kibana8

	if [ ! -d "$STAGE_MNT/usr/local/www/kibana8/config" ]; then
		mkdir "$STAGE_MNT/usr/local/www/kibana8/config"
	fi
	touch "$STAGE_MNT/usr/local/www/kibana8/config/kibana.yml"
	chown -R 80:80 "$STAGE_MNT/usr/local/www/kibana8"
}

install_elasticsearch()
{
	#install_elasticsearch5
	#install_elasticsearch6
	#install_elasticsearch7
	install_elasticsearch8
}

install_beats()
{
	stage_pkg_install beats8 || stage_port_install sysutils/beats8

	local _xcfg="$STAGE_MNT/usr/local/etc/beats/metricbeat.modules.d/elasticsearch-xpack.yml"
	cp "$STAGE_MNT/usr/local/share/examples/beats/metricbeat.modules.d/elasticsearch-xpack.yml.disabled" "$_xcfg"
	sed_inplace \
		-e "/hosts:/ s/localhost/$(get_jail_ip4 elasticsearch)/" \
		"$_xcfg"

	if ! stage_exec -c 'cd /usr/local/etc/beats && metricbeat modules enable elasticsearch-xpack'; then
		echo "KNOWN ERROR: see https://bugs.freebsd.org/bugzilla/show_bug.cgi?id=272701"
		return
	fi
	stage_sysrc metricbeat_enable=YES
}

# On FreeBSD, 8.19+ disables native access (rlimits, syscall filter, zstd)
# unless jvm.options names where the port installed its native libraries.
add_native_jvm_options()
{
	local _pkg_jvm="$STAGE_MNT/usr/local/etc/elasticsearch/jvm.options"
	local _data_jvm="$STAGE_MNT/data/etc/jvm.options"

	for _prop in es.nativelibs.path org.elasticsearch.nativeaccess.enableVectorLibrary; do
		if grep -q "^-D$_prop=" "$_data_jvm"; then continue; fi

		local _line
		_line=$(grep "^-D$_prop=" "$_pkg_jvm" 2>/dev/null) || _line=""
		if [ -n "$_line" ]; then
			tell_status "adding $_line to jvm.options"
			echo "$_line" >> "$_data_jvm"
		fi
	done
}

configure_elasticsearch()
{
	local _conf="$STAGE_MNT/usr/local/etc/elasticsearch/elasticsearch.yml"
	local _data_conf="$STAGE_MNT/data/etc/elasticsearch.yml"

	if [ ! -f "$STAGE_MNT/data/etc/jvm.options" ]; then
		if [ -f "$ZFS_JAIL_MNT/elasticsearch/usr/local/etc/elasticsearch/jvm.options" ]; then
			tell_status "preserving jvm.options"
			cp "$ZFS_JAIL_MNT/elasticsearch/usr/local/etc/elasticsearch/jvm.options" "$STAGE_MNT/data/etc/"
		else
			cp "$STAGE_MNT/usr/local/etc/elasticsearch/jvm.options" "$STAGE_MNT/data/etc/"
		fi
	fi
	add_native_jvm_options

	if [ ! -f "$STAGE_MNT/data/etc/log4j2.properties" ]; then
		tell_status "installing log4j2.properties"
		cp "$STAGE_MNT/usr/local/etc/elasticsearch/log4j2.properties" "$STAGE_MNT/data/etc/"
		chown 965 "$STAGE_MNT/data/etc/log4j2.properties"
	fi

	sed_inplace \
		-e "/^#network.host:/ s/#//; s/192.168.0.1/$(get_jail_ip4 stage)/" \
		-e '/^#node.name/ s/^#//; s/node-1/stage/' \
		-e '/^#cluster.initial/ s/^#//; s/node-1/stage/; s/, "node-2"//' \
			"$_conf"

	if [ -f "$_data_conf" ]; then
		tell_status "preserving installed elasticsearch.yml"
	else
		tell_status "installing elasticsearch.yml"
		mkdir -p "$STAGE_MNT/data/etc"
		printf 'cp %s %s\n' "$_conf" "$_data_conf"
		cp "$_conf" "$_data_conf"
		chown 965 "$_data_conf"

		sed_inplace \
			-e "/^network.host:/ s/$(get_jail_ip4 stage)/$(get_jail_ip4 elasticsearch)/" \
			-e '/^path.data: / s/var/data/' \
			-e '/^path.logs: / s/var/data/' \
			-e '/^path\./ s/\/elasticsearch//' \
			-e '/^#cluster_name/ s/^#//; s/my-application/mail-toaster/' \
			-e '/^node.name/ s/stage/mt1/' \
			-e '/^cluster.initial/ s/stage/mt1/' \
				"$_data_conf"

		if ! grep -qs xpack.security.enabled "$_data_conf"; then
			tee -a "$_data_conf" <<EO_ES_CONF
xpack.security.enabled: false
EO_ES_CONF
		fi
	fi
}

configure_kibana()
{
	tell_status "configuring kibana"

	stage_sysrc kibana_syslog_output_enable=YES
	stage_sysrc kibana_enable=YES

	if [ -f "$STAGE_MNT/data/etc/kibana.yml" ]; then
		tell_status "preserving kibana.yml"
		return
	fi

	chown 80:80 "$STAGE_MNT/usr/local/etc/kibana/kibana.yml"

	sed_inplace \
		-e 's/^#server.basePath: ""/server.basePath: "\/kibana"/' \
		"$STAGE_MNT/usr/local/etc/kibana/kibana.yml"

	tell_status "installing default kibana.yml"
	cp "$STAGE_MNT/usr/local/etc/kibana/kibana.yml" "$STAGE_MNT/data/etc/"
}

start_elasticsearch()
{
	tell_status "configuring Elasticsearch"
	stage_sysrc elasticsearch_enable=YES

	tell_status "starting Elasticsearch"
	stage_exec service elasticsearch start

	tell_status "generating a Kibana setup token"
	echo
	stage_exec /usr/local/lib/elasticsearch/bin/elasticsearch-create-enrollment-token \
		--scope kibana --url http://172.16.15.254:9200 \
		|| echo "ERROR: could not create Kibana enrollment token"
	echo

	tell_status "starting Kibana"
	stage_exec service kibana start
	#stage_exec bash -c "cd /usr/local/www/kibana8 && su -m www -c /usr/local/www/kibana8/bin/kibana"
	#stage_exec service kibana start
}

test_elasticsearch()
{
	tell_status "testing Elasticsearch (listening 9200)"
	stage_listening 9200 10 3

	tell_status "testing Kibana (listening 5601)"
	echo "kibana has initial setup to do, it takes a few..."
	stage_listening 5601 30 5
}

post_configure()
{
	tell_status "switching configuration to /data"
	stage_sysrc elasticsearch_config=/data/etc
	stage_sysrc kibana_config=/data/etc/kibana.yml
}

base_snapshot_exists
create_staged_fs elasticsearch
start_staged_jail elasticsearch
install_elasticsearch
configure_elasticsearch
configure_kibana
start_elasticsearch
test_elasticsearch
install_beats
post_configure
promote_staged_jail elasticsearch
