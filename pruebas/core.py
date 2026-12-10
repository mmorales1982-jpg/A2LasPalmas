# Port 1:1 de Core/*.swift para pruebas
import math, bisect
def angdiff(a,b):
    d=abs((a-b)%360); return 360-d if d>180 else d
class Geo:
    def __init__(s,route):
        s.r=route; pts=route['coords']; s.lat0,s.lon0=pts[0]
        s.ky=111132.0; s.kx=111320.0*math.cos(math.radians(s.lat0))
        s.xs=[(p[1]-s.lon0)*s.kx for p in pts]; s.ys=[(p[0]-s.lat0)*s.ky for p in pts]
        s.cum=[0.0]
        for i in range(1,len(pts)): s.cum.append(s.cum[-1]+math.hypot(s.xs[i]-s.xs[i-1],s.ys[i]-s.ys[i-1]))
        s.total=s.cum[-1]; s.n=len(pts)-1
    def xy(s,lat,lon): return ((lon-s.lon0)*s.kx,(lat-s.lat0)*s.ky)
    def ll(s,x,y): return (s.lat0+y/s.ky, s.lon0+x/s.kx)
    def sb(s,i): return (math.degrees(math.atan2(s.xs[i+1]-s.xs[i],s.ys[i+1]-s.ys[i]))+360)%360
    def lb(s,v): return bisect.bisect_left(s.cum,v)
    def seg(s,i,x,y):
        ax,ay,bx,by=s.xs[i],s.ys[i],s.xs[i+1],s.ys[i+1]; dx,dy=bx-ax,by-ay; l2=dx*dx+dy*dy
        t=((x-ax)*dx+(y-ay)*dy)/l2 if l2>0 else 0; t=min(1,max(0,t))
        return dict(s=s.cum[i]+t*(s.cum[i+1]-s.cum[i]),dist=math.hypot(x-ax-t*dx,y-ay-t*dy),seg=i,bearing=s.sb(i))
    def project(s,lat,lon,smin=-math.inf,smax=math.inf,heading=None,maxhd=75):
        x,y=s.xy(lat,lon)
        i0=max(0,s.lb(smin)-1) if math.isfinite(smin) else 0
        i1=min(s.n-1,s.lb(smax)) if math.isfinite(smax) else s.n-1
        best=None
        for i in range(i0,i1+1):
            r=s.seg(i,x,y)
            if heading is not None and angdiff(heading,r['bearing'])>maxhd: continue
            if best is None or r['dist']<best['dist']: best=r
        return best
    def passes(s,lat,lon,maxd,minsep=60):
        x,y=s.xy(lat,lon); c=[r for r in (s.seg(i,x,y) for i in range(s.n)) if r['dist']<=maxd]
        c.sort(key=lambda r:r['s']); g=[]
        for r in c:
            if g and r['s']-g[-1]['s']<minsep:
                if r['dist']<g[-1]['dist']: g[-1]=r
            else: g.append(r)
        return g
    def point(s,v):
        v=min(max(0,v),s.total); i=max(0,s.lb(v)-1); i=min(i,s.n-1)
        sg=s.cum[i+1]-s.cum[i]; t=(v-s.cum[i])/sg if sg>0 else 0
        return s.ll(s.xs[i]+t*(s.xs[i+1]-s.xs[i]), s.ys[i]+t*(s.ys[i+1]-s.ys[i]))
    def bearing(s,v):
        i=max(0,s.lb(min(max(0,v),s.total))-1); i=min(i,s.n-1); return s.sb(i)

class Tracker:
    def __init__(s,g): s.g=g; s.s=0; s.located=False; s.off=False; s.lat=0; s.cnt=0; s.tol=35; s.fixes=4; s.lastT=None; s.goodT=0; s.cand=None
    def update(s,lat,lon,acc,heading,ms=0,t=0):
        g=s.g
        dt=max(1.0,t-s.lastT) if s.lastT is not None else 1.0
        s.lastT=t
        if acc>60: return None
        if not s.located:
            w=g.project(lat,lon,0,400,heading); gl=g.project(lat,lon,heading=heading)
            pick=w if (w and w['dist']<=s.tol) else gl
            if pick and pick['dist']<=s.tol+15: s.s=pick['s']; s.located=True; s.goodT=t
            return None
        adv=40+max(ms,8)*dt*2
        loc=g.project(lat,lon,s.s-60,s.s+adv,heading,100)
        if loc and loc['dist']<=s.tol+(-10 if s.off else 0):
            s.s=max(s.s-20,loc['s']); s.cnt=0; s.cand=None; s.goodT=t
            if s.off: s.off=False; return 'back'
            return None
        reach=s.s+60+max(ms,10)*max(1,t-s.goodT)*1.5
        lost=s.off and t-s.goodT>45 and heading is not None
        gg=g.project(lat,lon,heading=heading,maxhd=45) if lost else g.project(lat,lon,s.s-100,reach,heading,60)
        if gg and gg['dist']<=25:
            ok=s.cand is not None and abs(gg['s']-(s.cand+max(ms,0)*dt))<40
            s.cand=gg['s']
            if ok:
                s.s=gg['s']; s.cnt=0; s.cand=None; s.goodT=t
                if s.off: s.off=False; return 'back'
                return None
        else: s.cand=None
        s.cnt+=1
        if not s.off and s.cnt>=s.fixes: s.off=True; return 'off'
        return None

class Announcer:
    def __init__(s,steps): s.st=steps; s.far=set(); s.near=set(); s.ni=1
    def nxt(s,v):
        i=max(1,s.ni)
        while i<len(s.st) and s.st[i]['s']<v-5: i+=1
        s.ni=i; return (i,s.st[i]) if i<len(s.st) else None
    def update(s,v,ms):
        n=s.nxt(v)
        if not n: return None
        i,st=n; d=st['s']-v; sp=max(ms,5); far=max(150,sp*12); near=max(35,sp*4)
        if d<=near and i not in s.near:
            s.near.add(i); s.far.add(i); t=st['text']
            if i+1<len(s.st) and s.st[i+1]['s']-st['s']<70 and s.st[i+1]['type']!='arrive':
                t+=" Y a continuación, "+s.st[i+1]['text']; s.far.add(i+1)
            return t
        if d<=far and d>near+20 and i not in s.far:
            s.far.add(i); return f"En {round(d)} m, "+st['text']
        return None

class Evaluator:
    def __init__(s,signs,prewarn=True):
        s.t=[dict(rs=r,active=False,done=False,warned=False,stops=0,since=None,counted=False,mink=math.inf,first=None) for r in sorted(signs,key=lambda r:r['s'])]
        s.pw=prewarn
    def update(s,v,kmh,t,onroute):
        ev=[]
        for tr in s.t:
            if tr['done']: continue
            d=tr['rs']['s']-v
            if d>600: break
            if s.pw and not tr['warned'] and d>20 and d<=max(70,kmh/3.6*8): tr['warned']=True; ev.append(('warn',tr['rs']['kind']))
            if d<=40 and d>=-20 and onroute:
                tr['active']=True; tr['mink']=min(tr['mink'],kmh)
                if kmh<1.5:
                    if tr['since'] is None: tr['since']=t
                    if not tr['counted'] and t-tr['since']>=1.0:
                        tr['stops']+=1; tr['counted']=True
                        if tr['first'] is None: tr['first']=v
                else:
                    tr['since']=None
                    if kmh>=2.5: tr['counted']=False
            if d<-20:
                tr['done']=True
                if tr['active']: ev.append(('result',s.ev(tr)))
        return ev
    def ev(s,tr):
        k=tr['rs']['kind']; m=tr['mink']
        if k=='stop':
            v='bad' if tr['stops']==0 else 'ok'
            if tr['first'] is not None and tr['rs']['s']-tr['first']>20 and v=='ok': v='warn'
        else:
            v='ok' if (tr['stops']>0 or m<=15) else ('warn' if m<=25 else 'bad')
        return dict(kind=k,verdict=v,stops=tr['stops'],mink=round(m,1),s=tr['rs']['s'])

def matcher_applies(sign,pas,ints):
    if sign.get('origin')=='user':
        b=sign.get('bearing'); return True if b is None else angdiff(b,pas['bearing'])<=60
    tw=None
    if sign.get('wayBearings'):
        al=False
        for wb in sign['wayBearings']:
            d=angdiff(wb,pas['bearing'])
            if d<=40: al=True; tw=True; break
            if d>=140: al=True; tw=False; break
        if not al: return False
    dt=sign.get('direction')
    if dt and tw is not None:
        return tw if dt=='forward' else (not tw)
    ahead=next((x-pas['s'] for x in ints if x>=pas['s']-3),math.inf)
    behind=next((pas['s']-x for x in reversed(ints) if x<pas['s']-3),math.inf)
    if ahead>45: return False
    if behind<15 and behind<ahead: return False
    return True
