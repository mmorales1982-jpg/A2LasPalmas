import random,collections,re
src=open('test.py').read().split("for r in R:")[0]
exec(src)
stats=collections.Counter(); fails=collections.Counter(); offs=0; n=0
for seed in range(30):
    random.seed(100+seed)
    for r in R:
        geo=Geo(r); ints=r['intersections']
        cand=[x for x in ints if 60<x<geo.total-60]
        # señales separadas al menos 120 m para aislar cada caso
        pick=[];
        for x in random.sample(cand,len(cand)):
            if all(abs(x-p)>120 for p in pick): pick.append(x)
            if len(pick)==8: break
        pick.sort()
        signs=[dict(s=p-10,kind='stop' if k%2==0 else 'gw') for k,p in enumerate(pick)]
        behav={0:('stop',1,3),2:('stop',2,2),4:('roll',6),6:('roll',12),1:('gw',12),3:('gw',20),5:('gw',35),7:('stop',1,1.5)}
        expect={0:('ok',1),2:('ok',2),4:('bad',0),6:('bad',0),1:('ok',None),3:('warn',None),5:('bad',None),7:('ok',1)}
        o=drive(geo,signs,behav); n+=1
        offs+=sum(1 for e in o['off'] if e[0]=='off')
        got={}
        for x in o['res']:
            i=[k for k,sg in enumerate(signs) if abs(sg['s']-x['s'])<0.01][0]; got[i]=x
        for i,(v,st) in expect.items():
            g=got.get(i); key=f"{i}:{behav[i]}"
            stats[key]+=1
            if not g or g['verdict']!=v or (st is not None and g['stops']!=st): fails[key]+=1
print('runs',n,'falsos fuera-de-ruta',offs)
for k in sorted(stats): print(f"{k:22} aciertos {stats[k]-fails[k]}/{stats[k]}")
