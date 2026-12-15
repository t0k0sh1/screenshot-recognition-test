# Answer key: current.html vs new_diff.html

`current.html` vs `new.html` is the control pair (no content differences; design only).
`current.html` vs `new_diff.html` contains the following intended differences.

## Table values
| # | Row (No.) | Column | current | new_diff |
|---|-----------|--------|---------|----------|
| 1 | 3 | 金額（円） | 98,700 | 97,800 |
| 2 | 合計 | 金額（円） | 1,343,920 | 1,343,020 |
| 3 | 6 | 受注日 | 2026/12/04 | 2026/12/03 |
| 4 | 9 | 担当者 | 鈴木 花子 | 田中 健太 |

## Column alignment (all rows incl. header)
| # | Column | current | new_diff |
|---|--------|---------|----------|
| 5 | 数量 | right | center |
| 6 | 金額（円） | right | left |

## Button state
| # | Button | current | new_diff |
|---|--------|---------|----------|
| 7 | 更新 | disabled | enabled |

## Design-only differences (should NOT be reported as defects)
- Header cell alignment differs (current: centered headers, new: left-aligned headers except No./受注日/ステータス).
- 件数 display: "検索結果：10件" (one line) vs heading "検索結果" + "10件".
- Completion message: bottom status bar vs green alert at top.
- ステータス shown as colored badges in new.
