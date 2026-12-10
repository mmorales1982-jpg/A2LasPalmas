import json,math,random
from core import *
DEBUG=False
random.seed(1)
R=json.load(open('routes.json'))['routes']

def drive(geo,signs,behav,noise=8,detour=None,hz=1.0):
    """behav: dict sign-index -> ('stop',n_stops,hold) | ('roll',kmh) | ('gw',kmh)"""
    tr=Tracker(geo); an=Announcer(geo.r['steps']); ev=Evaluator(signs)
    s=0;v=0;t=0;out=dict(ann=[],res=[],off=[],warn=0)
    handled=set(); holds=[]; creep=[-1]; 
    bx,by=random.gauss(0,noise/2),random.gauss(0,noise/2)
    while s<geo.total+20 and t<4000:
        target=9.0
        nxt=[(i,r) for i,r in enumerate(signs) if r['s']>s-6 and i not in handled]
        if nxt:
            i,r=nxt[0]; d=r['s']-r['s']*0+r['s']-s - r['s']; d=r['s']-s
            b=behav.get(i,('stop',1,3) if r['kind']=='stop' else ('gw',12))
            if b[0]=='stop':
                if d<40: target=min(target,math.sqrt(max(0,2*2.0*(d-2))))
                if d<=3:
                    if not holds: holds=[t+b[2]]*b[1]; cnt=[0]
                    # n stops: hold, creep 1.5m, hold
                    if creep[0]>t: pass
                    elif t<holds[0]: target=0; v=0
                    else:
                        holds.pop(0)
                        if holds: holds[0]=t+2.5+b[2]; creep[0]=t+2.5  # avance lento 1 m/s durante 2,5 s
                        else: handled.add(i)
            elif b[0]=='roll':
                if d<40: target=b[1]/3.6
                if d<0.5: handled.add(i)
            else:
                if d<35: target=b[1]/3.6
                if d<0.5: handled.add(i)
        if creep[0]>t: target=1.0; v=1.0
        if holds and target==0 and not creep[0]>t: v=0
        else: v=min(target,v+1.5/hz) if target>v else max(target,v-2.5/hz)
        s+=v/hz; t+=1/hz
        lat,lon=geo.point(s)
        # GPS: ruido correlacionado (paseo aleatorio) + blanco
        bx=0.9*bx+random.gauss(0,noise*0.3); by=0.9*by+random.gauss(0,noise*0.3)
        x,y=geo.xy(lat,lon); x+=bx; y+=by
        if detour and detour[0]<s<detour[1]: x+=80  # desvío lateral de 80 m
        lat,lon=geo.ll(x,y)
        kmh=abs(v*3.6+random.gauss(0,0.8)) if v>0 else abs(random.gauss(0,0.45))
        hd=geo.bearing(s) if kmh>8 else None
        e=tr.update(lat,lon,noise,hd,kmh/3.6,t)
        if e: out['off'].append((e,round(s)))
        if not tr.located: continue
        a=an.update(tr.s,kmh/3.6)
        if a: out['ann'].append((round(tr.s),a))
        if DEBUG and abs(signs[2]['s']-tr.s)<45: print(f'  t={t:.0f} s_true={s:.1f} s_trk={tr.s:.1f} d={signs[2]["s"]-tr.s:.1f} v={v:.2f} kmh={kmh:.1f}')
        for kind,x in ev.update(tr.s,kmh,t,not tr.off):
            if kind=='result': out['res'].append(x)
            else: out['warn']+=1
    out['finalS']=round(tr.s); out['t']=t
    return out

for r in R:
    geo=Geo(r)
    ints=r['intersections']
    # señales sintéticas: 10 m antes de intersecciones elegidas al azar
    cand=[x for x in ints if 60<x<geo.total-60]
    pick=sorted(random.sample(cand,8))
    signs=[dict(s=p-10,kind='stop' if k%2==0 else 'gw') for k,p in enumerate(pick)]
    behav={0:('stop',1,3),2:('stop',2,2),4:('roll',6),6:('roll',12),1:('gw',12),3:('gw',20),5:('gw',35),7:('stop',1,1.5)}
    expect={0:'ok',2:'ok',4:'bad',6:'bad',1:'ok',3:'warn',5:'bad',7:'ok'}
    o=drive(geo,signs,behav)
    got={}
    for x in o['res']:
        i=[k for k,sg in enumerate(signs) if abs(sg['s']-x['s'])<0.01][0]; got[i]=x
    fails=[(i,expect[i],got.get(i)) for i in expect if got.get(i,{}).get('verdict')!=expect[i]]
    steps=len(r['steps'])-1
    annSteps=len(o['ann'])
    print(f"{r['id']}: total {round(geo.total)} m final_s {o['finalS']} t={o['t']/60:.1f}min results {len(o['res'])}/8 fails {fails} stops2={got.get(2,{}).get('stops')} off={o['off']} anns={annSteps} steps={steps}")
