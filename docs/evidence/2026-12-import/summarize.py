import csv,glob,statistics,collections
groups=collections.defaultdict(list)
for pattern in ['results/base-*.tsv','final/src-*.tsv']:
 for path in sorted(glob.glob(pattern)):
  data=list(csv.DictReader(open(path),delimiter='\t'))
  assert len(data)==45,(path,len(data))
  for r in data:
   r['retained_B']=int(r['lua_after_B'])-int(r['lua_before_B'])
   groups[int(r['songs']),int(r['file_B']),r['action'],r['variant']].append(r)
assert len(groups)==270
with open('medians.tsv','w') as f:
 keys=['peak_rise_B','retained_B','parent_cpu_us','first_model_parent_cpu_us_excluding_transport','full_read_B','compared_B','staged_bytes','views','requests','u_bytes','c_bytes','j_bytes','v_bytes']
 print('initial_songs','file_B','action','variant',*keys,sep='\t',file=f)
 for g,rows in sorted(groups.items()):
  assert len(rows)==3
  print(*g,*(statistics.median(int(r[k]) for r in rows) for k in keys),sep='\t',file=f)
