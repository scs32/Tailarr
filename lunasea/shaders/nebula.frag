#version 460 core
#include <flutter/runtime_effect.glsl>

// The rest of a star that burst: golden and red threads of gas around a cold
// blue light, seen through the whole depth of the cloud.
//
// Everything here comes from how such a cloud really looks. Gas near the star is
// hot and shines teal, farther out gold, and at the rim the red of hydrogen.
// A front that runs through it presses the gas together, and there it's brighter.
// The motion itself is counted in Dart (nebula_motion.dart).
//
// ⚠️ It fades out before the side of its picture. What is cut off there shows as
// a square.
//
// Set by their place, in this order: 0-1 uSize, 2 uTime, 3 uPhase, 4 uLevel,
// 5 uRadius, 6-9 uShock (how far the fronts are), 10-13 uPunch (how strong),
// 14 uBorn (0: no star yet, only cold gas), 15 uSpin (how often the light went around).
precision highp float;

uniform vec2 uSize;
uniform float uTime;
uniform float uPhase;
uniform float uLevel;
uniform float uRadius;
uniform vec4 uShock;
uniform vec4 uPunch;
uniform float uBorn;
uniform float uSpin;

out vec4 fragColor;

float hash(vec3 p){p=fract(p*.3183099+.1);p*=17.;return fract(p.x*p.y*p.z*(p.x+p.y+p.z));}
float noise(vec3 x){vec3 i=floor(x),f=fract(x);f=f*f*f*(f*(f*6.-15.)+10.);
 return mix(mix(mix(hash(i),hash(i+vec3(1,0,0)),f.x),mix(hash(i+vec3(0,1,0)),hash(i+vec3(1,1,0)),f.x),f.y),
 mix(mix(hash(i+vec3(0,0,1)),hash(i+vec3(1,0,1)),f.x),mix(hash(i+vec3(0,1,1)),hash(i+vec3(1,1,1)),f.x),f.y),f.z);}
// Each size of eddy is turned against the one before, or the grid of the noise shows.
const mat3 TURN=mat3(0.,.80,.60,-.80,.36,-.48,-.60,-.48,.64);
float fbm(vec3 p){float v=0.,a=.5;for(int i=0;i<4;i++){v+=a*noise(p);p=TURN*p*2.07+3.1;a*=.5;}return v;}
float web(vec3 p){float v=0.,a=.55;for(int i=0;i<3;i++){float n=1.-abs(2.*noise(p)-1.);v+=a*n*n*n;p=TURN*p*2.1+5.3;a*=.5;}return v;}
vec3 turn(vec3 s,float a){float c=cos(a),d=sin(a);return vec3(c*s.x+d*s.z,s.y,c*s.z-d*s.x);}
float star(vec2 p,float size){float d=length(p);vec2 q=abs(p);
 return exp(-d*d/(size*size))+.10*exp(-d/(size*2.2))+.5*exp(-q.x/(size*3.6))*exp(-q.y/(size*.22))+.5*exp(-q.y/(size*3.6))*exp(-q.x/(size*.22));}
// The fronts that each word sends out
float front(float d){vec4 x=(vec4(d)-uShock)/(.05+.05*uShock);return dot(uPunch,exp(-x*x));}
// Before the line is open: a light that runs around the cold cloud
vec4 rim(vec2 p){
 float r=length(p),turnOf=fract(atan(p.y,p.x+1e-4)/6.2832-uSpin);
 float arc=exp(-pow((r-.80)/.022,2.))*(.10+1.5*pow(turnOf,5.)*smoothstep(0.,.03,1.-turnOf));
 return vec4(vec3(.62,.96,.90)*arc,clamp(arc,0.,1.));
}
void main(){
 vec2 at=FlutterFragCoord().xy;
 vec2 p=(at*2.-uSize)/uSize.y;
 if(dot(p,p)>=1.){fragColor=vec4(0.);return;}
 float L=uLevel,R=uRadius;
 vec2 q=p/R;
 vec3 sum=vec3(0.);float through=1.;
 const int N=18;
 for(int i=0;i<N;i++){
  float z=1.05-2.1*(float(i)+.5)/float(N);
  vec3 s=vec3(q,z);float d=length(s);
  if(d>1.3)continue;
  float hit=front(d);
  vec3 g=s*(1.-.16*hit/(d+.25));          // a front pushes the gas along
  vec3 t=turn(g,uTime*.06),w=t*1.7+(.38+.30*L)*(vec3(noise(TURN*t*2.2+uPhase),noise(t.zxy*2.2+7.-uPhase),noise(t.yzx*TURN*2.2+13.+uPhase*.7))*2.-1.);
  float n=fbm(w*1.35);
  vec3 glow;float thick;
  float body=1.-smoothstep(.60,1.06,d+(n-.5)*.7);
  float f=smoothstep(.36,.88,web(w*1.42+4.));
  float cold=exp(-d*d*3.0),far=smoothstep(.20,.92,d+(n-.5)*.3);
  vec3 thread=mix(vec3(.55,.95,.92),vec3(1.,.66,.28),smoothstep(.08,.40,far));
  thread=mix(thread,vec3(1.,.27,.20),smoothstep(.60,1.,far));
  glow=mix(vec3(.16,.36,1.),thread,clamp(f*1.7,0.,1.));
  thick=body*(.07+.62*cold*n+2.5*f*(.30+.70*far));
  glow*=.85+.8*cold+L*(.45+1.2*cold)+(1.1+1.6*f)*hit;
  float a=1.-exp(-thick*.25);
  sum+=through*a*glow;
  through*=(1.-a*.5);
 }
 vec3 col=sum*1.5;
 float bright=.8+.8*L;
 float b=uBorn;                          // it flashes up when it ignites
 col+=vec3(.86,.93,1.)*star(p-vec2(.03,-.02)*R,.018+.018*L+.05*b*(1.-b))*bright*1.2*b*(1.+5.*(1.-b));
 // Brighter, not paler: the colour stays, and only the hottest turns white
 float m=max(max(col.r,col.g),col.b)+1e-4,lit=1.-exp(-m*1.15);
 col=mix(col/m,vec3(1.),smoothstep(1.6,5.,m)*.75)*lit;
 float fade=1.-smoothstep(.86,1.,length(p));
 float alpha=clamp(max(lit,(1.-through)*.6),0.,1.);
 if(b<1.){
  const float KEEP=.62;
  vec3 cold=dot(col,vec3(.3,.5,.2))*vec3(.46,.55,.86)*KEEP;
  vec4 w=rim(p);
  float lit_=smoothstep(0.,1.,b);
  w*=1.-lit_;
  col=mix(cold,col,lit_)+w.rgb;
  alpha=clamp(mix(alpha*KEEP,alpha,lit_)+w.a,0.,1.);
 }
 fragColor=vec4(min(col,vec3(alpha))*fade,alpha*fade);
}
