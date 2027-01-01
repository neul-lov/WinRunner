#!/bin/zsh
# 사파리의 Userscripts 확장이 읽는 폴더에 유튜브 스크립트를 넣거나(install) 뺀다(remove). status는 들어 있는지 본다.
# 스크립트와 WinRunner만 아는 비밀값을 새로 만든다. SCRIPTS와 DOMAIN을 주면 다른 자리에서 시험할 수 있다.
set -eu
cd "${0:A:h}/.."
folder=${SCRIPTS:-$HOME/Documents/Userscripts} domain=${DOMAIN:-local.winrunner.app}
file="$folder/winrunner-youtube-music.user.js"
case "${1:-}" in
  install)
    [ -d "$folder" ] || { echo "Userscripts 폴더가 없어요: $folder"; exit 1; }
    key=$(openssl rand -hex 32)
    (umask 077; sed "s/@KEY@/$key/" browser/youtube-music.user.js > "$file.new")
    defaults write "$domain" shell.musicKey "$key"
    mv "$file.new" "$file"
    echo "넣었어요. 열려 있는 유튜브는 새로고침하면 적용돼요." ;;
  remove)
    rm -f "$file"
    defaults delete "$domain" shell.musicKey 2>/dev/null || true
    echo "뺐어요." ;;
  status)
    key=$(defaults read "$domain" shell.musicKey 2>/dev/null || true)
    [ -n "$key" ] && grep -qF "$key" "$file" 2>/dev/null && echo "들어 있음" || echo "없음" ;;
  *) echo "쓰는 법: $0 install | remove | status"; exit 1 ;;
esac
