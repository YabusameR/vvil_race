# vvil_race

車のレースができる FiveM リソースです。

[English](#english)

> **試験版です。** 計算と進行は模擬テストで確かめましたが、ゲーム内ではまだ十分に試していません。

## できること

- 1人で走るタイムアタック。金・銀・銅の目標タイムがあり、1日に1コース1回分の賞金が出る
- 参加費を出し合う対戦（2〜8人）。2人なら1位が総取り、3人以上は70% / 30%。走っている間は相手の車とすり抜ける
- 観客は、スタート前に勝つ人へ賭けられる。人が少なくてもオッズが付くように、NPC も賭ける
- 車のカテゴリでクラス S・A・B・C・バイクに分け、記録も別々に残す
- 参加費と賭け金は DB に預かり、途中でサーバーが止まっても次の起動で返す

## 必要なもの

- qbx_core
- ox_lib
- oxmysql
- OneSync

Qbox のサーバー向けです。QBCore と ESX には対応していません。画面の文言は日本語だけです。

## 入れ方

1. `vvil_race` フォルダを `resources` に入れます（フォルダ名は変えないでください）
2. `server.cfg` に、必要なものより後に `ensure vvil_race` を足します

## コマンド

| コマンド | できること |
| --- | --- |
| `/racetrack new 名前 [周回数]` | 管理者。車で走りながら [E] で点を置き、[Enter] で保存。周回数を省くと片道 |
| `/racetrack list / delete 番号 / target 番号 倍率` | 管理者。一覧、削除、目標タイムの調整 |
| `/race` | コースの一覧、記録、参加、賭け |
| `/racequit` | 走行をやめる |

## 設定

最初はコースが1つもありません。`/racetrack new` で作ってください。賞金、参加費の上限、クラス分けは `config.lua` で変えられます。

## ライセンス

MIT

---

## English

Time trials, head-to-head races with entry fees, spectator betting and an in-car track editor. Made for Qbox. The in-game text is Japanese only. Requires qbx_core, ox_lib, oxmysql, OneSync. Put the `vvil_race` folder in `resources` and add `ensure vvil_race` after its dependencies. MIT licensed.
