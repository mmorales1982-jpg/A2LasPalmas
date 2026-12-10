import random,math
exec(open('test.py').read().split("for r in R:")[0])
# 1) desvío real de 80 m durante 300 m
random.seed(5); geo=Geo(R[0])
o=drive(geo,[],{},detour=(3000,3300)); print("Desvío R1 3000-3300:",o['off'],"final",o['finalS'],"/",round(geo.total))
# 2) GPS malo: ruido 10 m
fails=0;tot=0;offs=0
for sd in range(20):
    random.seed(300+sd)
    for r in R:
        geo=Geo(r); cand=[x for x in r['intersections'] if 60<x<geo.total-60]; pick=[]
        for x in random.sample(cand,len(cand)):
            if all(abs(x-p)>120 for p in pick): pick.append(x)
            if len(pick)==4: break
        pick.sort(); signs=[dict(s=p-10,kind='stop') for p in pick]
        behav={0:('stop',1,3),1:('stop',2,2),2:('roll',6),3:('stop',1,1.5)}; exp={0:('ok',1),1:('ok',2),2:('bad',0),3:('ok',1)}
        o=drive(geo,signs,behav,noise=10); offs+=sum(1 for e in o['off'] if e[0]=='off')
        got={}
        for x in o['res']:
            i=[k for k,sg in enumerate(signs) if abs(sg['s']-x['s'])<0.01][0]; got[i]=x
        for i,(v,st) in exp.items():
            tot+=1; g=got.get(i)
            if not g or g['verdict']!=v or g['stops']!=st: fails+=1; print('  fallo',r['id'],i,behav[i],g)
print(f"GPS ±10 m: aciertos STOP {tot-fails}/{tot}, falsos fuera-de-ruta {offs}")
# 3) Túnel: sin fixes 30 s en GC-23 (R3 s 1500-2300)
random.seed(9); geo=Geo([r for r in R if r['id']=='R3'][0])
tr=Tracker(geo); t=0; s=0; ev=[]
while s<4000:
    s+=16; t+=1   # ~58 km/h
    if 1500<s<2300: continue
    lat,lon=geo.point(s); e=tr.update(lat,lon,8,geo.bearing(s),16,t)
    if e: ev.append((e,s))
print("Túnel R3: eventos",ev,"s_tracker",round(tr.s),"real",s)
# 4) Matcher
geo=Geo(R[0]); ints=R[0]['intersections']; x=ints[20]
p=geo.passes(*geo.point(x-10),12)[0]
b=p['bearing']
print("Matcher: señal en vía alineada ->",matcher_applies(dict(wayBearings=[b]),p,ints))
print("Matcher: señal en vía transversal ->",matcher_applies(dict(wayBearings=[(b+90)%360]),p,ints))
print("Matcher: direction=backward alineada ->",matcher_applies(dict(wayBearings=[b],direction='backward'),p,ints))
pa=geo.passes(*geo.point(x+8),12)[0]
print("Matcher: señal 8 m DESPUÉS de intersección (sentido contrario) ->",matcher_applies(dict(),pa,ints))
