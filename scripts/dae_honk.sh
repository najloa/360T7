#!/bin/sh
set -eu

# 为 dae 和 honk 移除 v2ray
sed -i 's/ +v2ray-geoip +v2ray-geosite//' ./feeds/daeuniverse_packages/dae/Makefile ./feeds/daeuniverse_packages/honk/Makefile
sed -i ':a;N;$!ba;s/,[[:space:]]*'\''v2ray-geoip'\'', '\''v2ray-geosite'\''//' ./feeds/daeuniverse_packages/luci-lib-daeuniverse/htdocs/luci-static/resources/daeuniverse/service.js
perl -0pi -e '
s/^.*v2ray-geoip\|v2ray-geosite.*\n.*\n//mg;
s/ \\\n[[:space:]]*v2ray-geoip v2ray-geosite//g;
s/\tcase " \$\* " in\n\t\t\*" v2ray-geoip "\*\|\*" v2ray-geosite "\*\) ;;\n\t\t\*\) return 0 ;;\n\tesac\n//g;
' ./feeds/daeuniverse_packages/luci-lib-daeuniverse/root/usr/libexec/daeuniverse-pkg

# 增加规则集更新功能
sh "$GITHUB_WORKSPACE/scripts/patch-dae-geodata.sh" "$PWD/feeds/daeuniverse_packages"
