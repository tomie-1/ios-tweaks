import struct, zlib, sys
def num(i): return struct.pack('>I', i)
def chunk(k,d): return num(len(d))+k+d+num(zlib.crc32(k+d))
def pixel(x,y):
    a=abs(x-30)
    if (x-42)**2+(y-17)**2<38: return (255,188,69)
    if (x-42)**2+(y-17)**2<65: pass
    elif (a*a+(y-25)**2<141 or (25<=y<39 and a<12+max(y-32,0)*.55)
          or (a<16 and 38<=y<41) or a*a+(y-15)**2<12
          or (y>43 and a*a+(y-43)**2<25)): return (255,255,255)
    return (int(23+30*y/60),int(179-98*y/60),222)
for s in [2,3]:
    n=60*s
    data=bytearray()
    for y in range(n):
        data.append(0)
        for x in range(n):
            samples=[pixel((x+(i+.5)/3)/s,(y+(j+.5)/3)/s) for i in range(3) for j in range(3)]
            data.extend(sum(c)//9 for c in zip(*samples))
    open(f'{sys.argv[1]}/Icon60@{s}x.png','wb').write(b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',num(n)*2+bytes([8,2,0,0,0]))+chunk(b'IDAT',zlib.compress(data))+chunk(b'IEND',b''))
