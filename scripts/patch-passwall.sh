#!/bin/sh
set -eu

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
sed -i 's/GO_DEFAULT_VERSION:=1.26/GO_DEFAULT_VERSION:=1.27/g' ./feeds/packages/lang/golang/golang-values.mk
