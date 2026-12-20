import json

items_p = json.load(open(r'D:\GreyHarbor\data\items_pending.json', encoding='utf-8'))
h = open(r'D:\GreyHarbor\item_stats.html', encoding='utf-8').read()
if '待确认导入物品' in h:
    print('already injected')
else:
    rows = ''
    for iid, v in sorted(items_p.items()):
        w = v.get('weapon', {})
        if w:
            pl = int(w.get('pellets', 1))
            dt = (str(int(w.get('dmg', 0))) + '×' + str(pl)) if pl > 1 else str(int(w.get('dmg', 0)))
            st = dt + ' 伤害 · 弹匣 ' + str(int(w.get('mag', 0))) + ' · 武器·' + str(w.get('class', ''))
        elif v.get('type') == 'melee':
            mm = v.get('melee', {})
            st = '伤害 ' + str(int(mm.get('dmg', 0))) + ' · 范围 ' + str(int(mm.get('range', 0)))
        elif v.get('type') == 'armor':
            st = '护甲 +' + str(int(v.get('armor', 0)))
        elif v.get('explosive'):
            st = '投掷物 伤害 ' + str(int(v['explosive'].get('dmg', 0)))
        elif v.get('effect'):
            import json as j2
            st = j2.dumps(v['effect'], ensure_ascii=False)
        else:
            st = '—'
        mask = '<br>'.join(v.get('mask', []))
        rows += ('<tr><td class="icon-cell"><div class="icon-box"><img src="assets/art/icons/'
                 + v.get('icon', '') + '.png" onerror="this.style.display=&quot;none&quot;"></div></td>'
                 + '<td class="mono">' + iid + '</td><td><b>' + v.get('name', '') + '</b></td>'
                 + '<td><span class="badge type-' + v.get('type', '') + '">' + v.get('type', '') + '</span></td>'
                 + '<td class="mask-cell">' + mask + '</td><td class="num">' + str(int(v.get('value', 0))) + '</td>'
                 + '<td class="stat-cell">' + st + '</td><td class="effect-cell">' + (v.get('effect_text', '') or '—') + '</td></tr>')
    sec = ('<div style="margin-top:40px;border-top:3px solid #d8a85c;padding-top:16px">'
           + '<h2 style="color:#d8a85c">待确认导入物品（' + str(len(items_p)) + ' 件 · 尚未进入游戏）</h2>'
           + '<div class="sub">以下物品按 v8 表设计完毕但未启用。确认后告知将并入 items.json。</div>'
           + '<div class="table-wrap"><table><thead><tr><th>图标</th><th>ID</th><th>名称</th><th>类别</th><th>占格</th><th>价值</th><th>设计数值</th><th>效果</th></tr></thead>'
           + '<tbody>' + rows + '</tbody></table></div></div>')
    marker = '<div class="footer">'
    h = h.replace(marker, sec + marker, 1) if marker in h else h.replace('</body>', sec + '</body>', 1)
    open(r'D:\GreyHarbor\item_stats.html', 'w', encoding='utf-8').write(h)
    print('pending section injected:', len(items_p), '件')
