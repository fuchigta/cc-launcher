#!/bin/bash
# コミットメッセージの検査。lefthook の commit-msg と CI（commit-msg.yml）から呼ぶ。
# 使い方: bash scripts/check-commit-msg.sh <メッセージのファイル>
#
# 1. 件名（最初の空でない行）が Conventional Commits の形であること。
# 2. 件名に #N を書くなら、メッセージのどこかで Closes #N（GitHub のクローズキーワード）か
#    Refs #N で受けること。GitHub が閉じるのはキーワード直後の 1 件だけで、`... (#4)` は閉じず、
#    `fix: #6 #7` は #6 だけを閉じる（このリポジトリの #4・#7 は手動で閉じていた）。
#    イシューに触れないコミット（chore など）は #N を書かないので、この検査に掛からない。
# 3. 1 コミットで閉じるイシューは 1 つまで（イシューごとに 1 コミット）。
#
# git は commit-msg フックにコメント行と --verbose の diff が残ったままのファイルを渡すので、
# git がコミット時に捨てる部分（# で始まる行と scissors 行以降）を先に取り除く。

msg=$(sed -e '/^# -\{24\} >8 -\{24\}$/,$d' -e '/^#/d' "$1")
subject=$(printf '%s\n' "$msg" | sed -n '/[^[:space:]]/{p;q;}')
status=0

pattern='^(feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)(\(.+\))?(!)?: .+'
if ! printf '%s\n' "$subject" | grep -qE "$pattern"; then
  echo "コミットメッセージの件名がConventional Commitsフォーマットに従っていません。"
  echo "例: feat: ログイン機能を追加"
  echo "    fix(auth): トークン期限切れの修正"
  echo "型: feat fix docs style refactor perf test build ci chore revert"
  status=1
fi

# キーワード付きの参照から番号だけを取り出す。GitHub のキーワードは大文字小文字を区別せず、直後の : も許す。
numbers_after() {
  printf '%s\n' "$msg" | grep -oiE "\\b($1):? +#[0-9]+" | grep -oE '[0-9]+$' | sort -u
}
closed=$(numbers_after 'close[sd]?|fix(e[sd])?|resolve[sd]?')
referenced=$(numbers_after 'refs?')

for n in $(printf '%s\n' "$subject" | grep -oE '#[0-9]+' | tr -d '#' | sort -u); do
  if ! printf '%s\n%s\n' "$closed" "$referenced" | grep -qx "$n"; then
    echo "件名の #$n の直前にクローズキーワードがありません（GitHub はキーワード直後の番号しか閉じません）。"
    echo "閉じるなら: fix: 説明 (Closes #$n)    閉じずに参照だけなら: (Refs #$n)"
    status=1
  fi
done

closed_count=$(printf '%s\n' "$closed" | grep -c .)
if [ "$closed_count" -gt 1 ]; then
  echo "1 コミットで閉じるイシューは 1 つまでです（イシューごとに 1 コミット）: $(printf '#%s ' $closed)"
  echo "git-cliff はコミット単位でリリースノートを作るので、イシューごとにコミットを分けてください。"
  status=1
fi

exit $status
