#!/usr/bin/env bash
# Baixa, compila e instala o vasm (m68k, sintaxe Motorola), tentando varias fontes.
set -u
URLS=(
  "http://sun.hasenbraten.de/vasm/release/vasm.tar.gz"
  "https://web.archive.org/web/2026id_/http://sun.hasenbraten.de/vasm/release/vasm.tar.gz"
  "https://web.archive.org/web/2025id_/http://sun.hasenbraten.de/vasm/release/vasm.tar.gz"
  "http://www.ibaug.de/vasm/vasm.tar.gz"
)
ok=0
for u in "${URLS[@]}"; do
  echo ">> tentando $u"
  rm -f vasm.tar.gz
  if curl -fsSL --retry 2 --max-time 120 "$u" -o vasm.tar.gz && tar tzf vasm.tar.gz >/dev/null 2>&1; then
    ok=1; break
  fi
done
if [ "$ok" = 1 ]; then
  tar xzf vasm.tar.gz
  make -C vasm CPU=m68k SYNTAX=mot -j"$(nproc)"
  sudo cp vasm/vasmm68k_mot /usr/local/bin/
else
  echo ">> tentando apt"
  sudo apt-get update && sudo apt-get install -y vasm || { echo "Nao consegui obter o vasm"; exit 1; }
fi
command -v vasmm68k_mot
