#!/bin/bash

sed -i '/192\.168\.1\.1/s/192\.168\.1\.1/192.168.5.1/g' \
    ./package/base-files/files/bin/config_generate

sed -i \
    -e "s/timezone='GMT0'/timezone='CST-8'/" \
    -e "s/zonename='UTC'/zonename='Asia\/Shanghai'/" \
    ./package/base-files/files/bin/config_generate

# WED
if [ "${FIRMWARE_SOURCE_INPUT:-openwrt}" != "mediatek-sdk" ]; then
  echo 'options mt7915e wed_enable=Y' >> package/system/ubox/files/modules.conf
fi

# 修改 Passwall
if [ "$FIRMWARE_VERSION_INPUT" = "openwrt-25.12" ]; then
  sed -i '/MetaCubeX\/geosite (CDN)"/a\	o:value("https://gh-proxy.com/https://raw.githubusercontent.com/najloa/rules/release/geosite.dat", translate("najloa/geosite"))' ./package/feeds/passwall_luci/luci-app-passwall/luasrc/model/cbi/passwall/client/rule.lua
  sed -i '/MetaCubeX\/geoip (CDN)"/a\	o:value("https://gh-proxy.com/https://raw.githubusercontent.com/najloa/rules/release/geoip.dat", translate("najloa/geoip"))' ./package/feeds/passwall_luci/luci-app-passwall/luasrc/model/cbi/passwall/client/rule.lua
  > ./package/feeds/passwall_luci/luci-app-passwall/root/usr/share/passwall/rules/chnlist
  telegram_ips=$(curl -s https://core.telegram.org/resources/cidr.txt) && \
  [ -n "$telegram_ips" ] && \
  rules_file="./package/feeds/passwall_luci/luci-app-passwall/root/usr/share/passwall/rules/proxy_ip" && \
  awk -v ips="$telegram_ips" 'BEGIN{split(ips, a, "\n"); for(i in a) if(a[i]!="") skip[a[i]]=1} !skip[$0]' "$rules_file" > "${rules_file}.tmp" && \
  echo "$telegram_ips" >> "${rules_file}.tmp" && \
  mv "${rules_file}.tmp" "$rules_file"
  # 替换 Go 版本
  # sed -i 's/GO_DEFAULT_VERSION:=1.26/GO_DEFAULT_VERSION:=1.27/g' ./feeds/packages/lang/golang/golang-values.mk
fi

if [ "$FIRMWARE_VERSION_INPUT" = "openwrt-25.12-dae" ] || [ "$FIRMWARE_VERSION_INPUT" = "openwrt-25.12-honk" ]; then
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
fi

fi
