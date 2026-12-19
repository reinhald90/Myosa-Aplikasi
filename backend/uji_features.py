import features as f

print('hard rm :', f.hard_hit('rm -rf /'))
print('hard ls :', f.hard_hit('ls -la'))
print('hard fw :', f.hard_hit('uf' + 'w disable'))
print('ro ls   :', f.is_read_only_cmd('ls -la /root'))
print('ro rm   :', f.is_read_only_cmd('rm -rf x'))
print('note    :', f.note_add('uji modul features'))
print('notes   :', len(f.note_list(5)))
d = f.doctor({'provider': {'api_key': 'x', 'model': 'm'}})
print('doctor  :', d['ok'], '/', d['total'])
for c in d['checks'][:6]:
    print('   ', c['name'], c['ok'], c['detail'][:50])
print('shield  :', f.shield_state())
print('modes   :', sorted(f.MODE_INFO))
print('roles   :', f.TEAM_ROLES)
