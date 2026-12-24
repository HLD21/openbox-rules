#!/bin/bash
# HY2 / UDP 一键优化脚本
# 作用: 提高 UDP 收发缓冲区(只升不降), 顺带开启 BBR+fq(对 TCP 协议有帮助)
# 用法: bash hy2-optimize.sh [--no-restart]
#   不带参数: 调系统参数 + 自动重启 xboard-node(systemd + Docker), 立刻生效
#   --no-restart: 只调参数, 不重启节点
set -e

if [ "$(id -u)" != "0" ]; then
  echo "请用 root 运行: sudo bash $0 $*"
  exit 1
fi

RESTART=1
[ "$1" = "--no-restart" ] && RESTART=0

get_sysctl() { sysctl -n "$1" 2>/dev/null || echo 0; }
max2() { if [ "$1" -gt "$2" ]; then echo "$1"; else echo "$2"; fi; }

echo "== 调整前 =="
echo "rmem_max=$(get_sysctl net.core.rmem_max) wmem_max=$(get_sysctl net.core.wmem_max) rmem_default=$(get_sysctl net.core.rmem_default) wmem_default=$(get_sysctl net.core.wmem_default)"
echo "拥塞控制=$(get_sysctl net.ipv4.tcp_congestion_control) qdisc=$(get_sysctl net.core.default_qdisc)"
nstat -az 2>/dev/null | grep -E '^Udp(Rcvbuf|Sndbuf)Errors' | awk '{print $1"="$2}' || true

# 只升不降: 已有更大的值(比如 256MB)保留
RMEM_MAX=$(max2 "$(get_sysctl net.core.rmem_max)" 16777216)
WMEM_MAX=$(max2 "$(get_sysctl net.core.wmem_max)" 16777216)
RMEM_DEF=$(max2 "$(get_sysctl net.core.rmem_default)" 1048576)
WMEM_DEF=$(max2 "$(get_sysctl net.core.wmem_default)" 1048576)

# 文件名用 zzz 排序靠后, 避免被其他 99-zz*.conf 覆盖(2号机实测踩过)
rm -f /etc/sysctl.d/99-hy2-udp-buffer.conf
CONF=/etc/sysctl.d/99-zzz-hy2-udp-buffer.conf
cat > "$CONF" <<EOF
# HY2 UDP buffer tuning (hy2-optimize.sh)
net.core.rmem_max = $RMEM_MAX
net.core.wmem_max = $WMEM_MAX
net.core.rmem_default = $RMEM_DEF
net.core.wmem_default = $WMEM_DEF
net.core.netdev_max_backlog = 5000
EOF

# BBR + fq: 内核支持才写
if grep -qw bbr /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null; then
  cat >> "$CONF" <<'EOF'
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
EOF
fi

sysctl -p "$CONF" >/dev/null

echo "== 调整后 =="
echo "rmem_max=$(get_sysctl net.core.rmem_max) wmem_max=$(get_sysctl net.core.wmem_max) rmem_default=$(get_sysctl net.core.rmem_default) wmem_default=$(get_sysctl net.core.wmem_default)"
echo "拥塞控制=$(get_sysctl net.ipv4.tcp_congestion_control) qdisc=$(get_sysctl net.core.default_qdisc)"
echo "配置文件: $CONF (重启机器后自动生效, 删掉它即可还原)"

if [ "$RESTART" = "1" ]; then
  echo "== 重启 xboard-node =="
  if systemctl is-active --quiet xboard-node 2>/dev/null; then
    systemctl restart xboard-node && echo "systemd xboard-node 已重启"
  fi
  if command -v docker >/dev/null 2>&1; then
    for c in $(docker ps --format '{{.Names}} {{.Image}}' 2>/dev/null | grep -i 'xboard-node' | awk '{print $1}'); do
      docker restart "$c" >/dev/null && echo "Docker $c 已重启"
    done
  fi
  sleep 3
  echo "-- 节点 UDP socket 缓冲 --"
  ss -ulnp -m 2>/dev/null | grep -A1 'xboard-node' || echo "(没看到 xboard-node 的 UDP socket)"
else
  echo "提示: 现有节点还是旧缓冲, 重启节点后生效; 或不带参数重跑本脚本"
fi

echo "完成。"
