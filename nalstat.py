import sys, collections
d=open(sys.argv[1],'rb').read()
pos=[];i=0
while True:
    i=d.find(b'\x00\x00\x01',i)
    if i<0: break
    pos.append(i+3); i+=3
c=collections.Counter(d[p]&31 for p in pos)
print(sys.argv[1], dict(sorted(c.items())))
print('first 25 types:', [d[p]&31 for p in pos[:25]])
