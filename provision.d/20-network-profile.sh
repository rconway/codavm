#!/usr/bin/env bash

configure_profile_dns() {
  local unit=/etc/systemd/system/codavm-dns.service
  local resolver=/etc/systemd/resolved.conf.d/zz-codavm-dns.conf

  if [[ "$NETWORK_PROFILE" != dns && "$NETWORK_PROFILE" != restricted ]]; then
    if [[ -f "$unit" ]]; then
      systemctl disable --now codavm-dns.service
      rm -f "$unit" "$resolver"
      systemctl daemon-reload
      systemctl restart systemd-resolved
    fi
    return
  fi

  apt-get install -y --no-install-recommends dnsmasq-base
  cat >"$unit" <<EOF
[Unit]
Description=Localcoda test DNS on the Docker bridge
After=docker.service systemd-resolved.service

[Service]
ExecStart=/usr/sbin/dnsmasq --keep-in-foreground --conf-file=/dev/null \\
  --bind-dynamic --interface=docker0 --except-interface=lo \\
  --no-resolv --server=127.0.0.53 --local=/corp.test/ \\
  --address=/xpkg.upbound.io.corp.test/nip.io.corp.test/127.0.0.2
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
  cat >"$resolver" <<EOF
[Resolve]
DNSStubListenerExtra=
Domains=corp.test
EOF
  systemctl restart systemd-resolved
  systemctl daemon-reload
  systemctl enable codavm-dns.service
  systemctl restart codavm-dns.service
}

configure_profile_ports() {
  local unit=/etc/systemd/system/codavm-ports.service
  local rules=/etc/codavm-ports.nft

  if [[ "$NETWORK_PROFILE" != ports && "$NETWORK_PROFILE" != restricted ]]; then
    if [[ -f "$unit" ]]; then
      systemctl disable --now codavm-ports.service
      rm -f "$unit" "$rules"
      systemctl daemon-reload
    fi
    return
  fi

  local ports="$PORT_MIN"
  if [[ "$PORT_MIN" != "$PORT_MAX" ]]; then
    ports="$PORT_MIN-$PORT_MAX"
  fi

  cat >"$rules" <<EOF
table ip codavm {
  chain tutorial_ports {
    type filter hook prerouting priority -110; policy accept;
    iifname "docker0" ip daddr ${EXT_IP_ADDR} tcp dport ${ports} counter drop
  }
}
EOF
  cat >"$unit" <<EOF
[Unit]
Description=Simulate inaccessible Localcoda published ports from containers
After=docker.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/sbin/nft -f ${rules}
ExecStop=/usr/sbin/nft delete table ip codavm

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable codavm-ports.service
  systemctl restart codavm-ports.service
}

NETWORK_PROFILE="${NETWORK_PROFILE:-normal}"
configure_profile_dns
configure_profile_ports
echo "==> Localcoda network profile: ${NETWORK_PROFILE}"
