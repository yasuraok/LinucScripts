# 実習スクリプト

LinuC レベル 3 300 試験（3PS）テキストの実習で使うスクリプトです。本編の指示に従って、phost の `lab` ユーザーで実行します。

## いつ、どれを実行するか

| いつ（本編の場所） | スクリプト | 何をするか |
|---|---|---|
| 第 1 章「phost に本テキストの教材投入」 | `ch01_a_phost_setup.sh` | 全章で使う道具（libvirt、Open vSwitch、Docker、OpenTofu、Ansible など）と、ラボのディレクトリ・SSH 鍵・labnet・クラウドイメージを用意する |
| 第 2 章 2.6.5 の冒頭 | `ch02_a_phost_start_migration.sh` | ライブマイグレーションの準備（NFS の共有、移動する VM mig01、移行先 phost2 の設定） |
| 第 2 章の終わり | `ch02_b_phost_down.sh` | 第 2 章の VM とライブマイグレーションの設定を片付ける |
| 第 3 章 3.4.1 | `ch03_a_phost_setup.sh` | bonding・VLAN の練習台（veth）と、Ceph の単ノードクラスタを用意する |
| 第 3 章の終わり | `ch03_b_phost_down.sh` | Ceph、OVS のブリッジ、veth を片付ける |
| 第 4 章 4.3.1 | `ch04_a_phost_setup.sh` | 私設レジストリを起動する |
| 第 4 章の終わり | `ch04_b_phost_down.sh` | 私設レジストリを片付ける |
| 第 6 章 6.4.1 | `ch06_a_phost_setup.sh` | 内側 VM n1・n2 を作り、Keepalived・HAProxy・Pacemaker の実習ができる状態にする |
| 第 6 章の終わり | `ch06_b_phost_down.sh` | n1・n2 を片付ける |
| 第 7 章 7.6 の冒頭 | `ch07_a_phost_setup.sh` | n1・n2、Ansible と OpenTofu の作業ディレクトリ、Zabbix を用意する |
| 第 7 章 7.6.3 の途中 | `ch07_b_phost_recreate_n1.sh <user-data>` | 編集した user-data で n1 を作り直す |
| 第 7 章の終わり | `ch07_c_phost_down.sh` | n1・n2、OpenTofu の t1、Zabbix を片付ける |

第 5 章には、実習用のスクリプトはありません。

## 名前の付け方

`chNN_<順番>_<実行するホスト>_<内容>.sh`

- `NN` は本編の章の番号です。`<順番>` の a・b・c は、その章の中で実行する順です。
- `<実行するホスト>` は、スクリプトを実行するホストです（このテキストでは、すべて phost）。別のホストで実行すると、最初の環境チェックで止まります。
- `<内容>` は、章の冒頭の準備が `setup`、章の途中の実習の準備が `start_…` などの動詞、章の終わりの片付けが `down` です。
- 片付け（`down`）は、その章が作ったものだけを消します。次の章の準備は、前の章の片付けが済んでいる前提です。
- うまくいかずにやり直すときは、その章の片付けを実行してから、準備のスクリプトをもう一度実行します。

## ディレクトリ

| 場所 | 中身 |
|---|---|
| `lib/` | スクリプトの部品（直接は実行しない）。`common.sh`（ログ・待ち合わせ）、`check_env.sh`（実行前の環境チェック）、`inner_vm.sh`（内側 VM と labnet）ほか、章ごとの部品 |
| `ch01/hyperv/` | 第 1 章で Windows（Hyper-V）側に使う PowerShell スクリプト |
| `ch02/` | 第 2 章 2.6.7 で使う OVF の定義ファイル |
| `ch06/` | n1・n2 の cloud-init の設定（user-data）。第 7 章でも使う |
| `ch07/` | 第 7 章の Ansible と OpenTofu の元のファイル（`ch07_a_phost_setup.sh` が `~/lab3ps` に写す） |
| `lab/` | 補助サービスの Docker Compose の定義（私設レジストリ、Zabbix） |
