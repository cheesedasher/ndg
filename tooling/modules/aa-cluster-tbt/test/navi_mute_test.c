/* Oldcustard e9a83a9; 2D family cases added. Host test for navi_mute.so's frame decision on REAL Qt 5.4.1 objects (the car's libQt5Core/libQt5DBus, run with the
   car rootfs' own loader). Builds QString / QByteArray / QVariant through the exported Qt constructors, asks
   navi_mute_probe() which muted ID (index) a call would hit, and checks QDBusMessage() + ~QDBusMessage() (the empty reply
   the hook returns). Usage: navi_mute_test <navi_mute.so> [3DH|2D]   exit 0 = all pass */
#include <dlfcn.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
typedef void *(*fromascii_t)(const char *, int);
typedef void (*ba_ctor_t)(void *self, const char *, int);
typedef void (*qv_ctor_t)(void *self, const void *);
typedef void (*msg_t)(void *);
typedef int (*probe_t)(const void *, const void *);
static fromascii_t fa; static ba_ctor_t bac; static qv_ctor_t qvba, qvqs; static probe_t probe;
static int fails;
static int run(const char *method, const unsigned char *b, int n, int want, const char *what){
  void *qs = fa(method,(int)strlen(method));
  void *ba; bac(&ba,(const char*)b,n);
  unsigned char qv[16]; memset(qv,0,sizeof qv); qvba(qv,&ba);
  int got = probe(&qs,qv);
  printf("  %s %-40s -> %2d (want %2d)\n", got==want?"PASS":"FAIL", what, got, want);
  if (got!=want) fails++;
  return got; }
int main(int argc, char **argv){
  if (argc<2){ fprintf(stderr,"usage\n"); return 2; }
  const char *fam = argc>2 ? argv[2] : "3DH";
  { char fp[]="/tmp/navi_mute_test_fam.XXXXXX"; int fd=mkstemp(fp); FILE *f = fd>=0 ? fdopen(fd,"w") : NULL;
    if (!f){ fprintf(stderr,"tmp\n"); return 2; } fprintf(f,"%s\n",fam); fclose(f); setenv("NAVI_MUTE_FAM",fp,1); }
  void *core=dlopen("libQt5Core.so.5",RTLD_NOW|RTLD_GLOBAL), *dbus=dlopen("libQt5DBus.so.5",RTLD_NOW|RTLD_GLOBAL);
  if (!core||!dbus){ fprintf(stderr,"Qt: %s\n",dlerror()); return 2; }
  void *so=dlopen(argv[1],RTLD_NOW); if (!so){ fprintf(stderr,"so: %s\n",dlerror()); return 2; }
  fa=(fromascii_t)dlsym(core,"_ZN7QString16fromAscii_helperEPKci");
  bac=(ba_ctor_t)dlsym(core,"_ZN10QByteArrayC1EPKci");
  qvba=(qv_ctor_t)dlsym(core,"_ZN8QVariantC1ERK10QByteArray");
  qvqs=(qv_ctor_t)dlsym(core,"_ZN8QVariantC1ERK7QString");
  probe=(probe_t)dlsym(so,"navi_mute_probe");
  msg_t mc=(msg_t)dlsym(dbus,"_ZN12QDBusMessageC1Ev"), md=(msg_t)dlsym(dbus,"_ZN12QDBusMessageD1Ev");
  if (!fa||!bac||!qvba||!qvqs||!probe||!mc||!md){ fprintf(stderr,"symbols missing\n"); return 2; }
  printf("Qt %s\n", ((const char*(*)(void))dlsym(core,"qVersion"))());
  static const unsigned char compass[]={0x04,0xcc,0x08,0x08,0,0,0x12,0,0,0,0};
  static const unsigned char lanep[]  ={0x06,0x40,0x08,0xaa,0,0,0,0xff,0xff,0xff,0};
  static const unsigned char dest[]   ={0x04,0xe8,0x08,0x01,0x11,0x13,0xff,0x11,0,0x60,0};
  static const unsigned char list[]   ={0x06,0x3e,0x08,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff};
  static const unsigned char pat[]    ={0x06,0x42,0x08,0,0,0xff,0xff,0xff,0xff,0,0};
  static const unsigned char noroute[]={0x00,0xc7,0x08,0xff,0,0,0,0,0,0,0};
  static const unsigned char route[]  ={0x00,0xc7,0x08,0xff,0,0,0x20,0,0,0,0};
  static const unsigned char adas[]   ={0x04,0x86,0x08,1,2,3,4,5,6,7,8};
  static const unsigned char cam[]    ={0x06,0x41,0x08,1,2,3,4,5,6,7,8};
  unsigned char lane[84]={0x06,0x80,0x51,0xf1,0x02,0x00,0x01,0x01}; unsigned char lane2[84]; memcpy(lane2,lane,84); lane2[1]=0x81;
  static const unsigned char txt[]    ={0x06,0xe7,0x04,0xf0,0,0,0};
  static const unsigned char isla_tp[]={0x06,0x45,0x04,0xf0,0,0,0};
  if (!strcmp(fam,"2D")){
    static const unsigned char c115[]={0x01,0x15,0x08,0x08,0,0,0,0,0,0,0xf0};
    static const unsigned char c123[]={0x01,0x23,0x08,0xff,0xff,0xff,0,0xff,0xff,0xff,0};
    static const unsigned char c1e7[]={0x01,0xe7,0x08,0xff,0xff,0xff,0,0xff,0xff,0xff,0};
    static const unsigned char c507[]={0x05,0x07,0x08,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff};
    static const unsigned char c3ca[]={0x03,0xca,0x08,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff};
    static const unsigned char nr2[] ={0x02,0x27,0x08,0xff,0,0,0,0,0,0,0};
    static const unsigned char pc2[] ={0x02,0x27,0x08,0xff,0,0,0x02,0x60,0,0,0};
    static const unsigned char c558[]={0x05,0x58,0x08,0xff,0,0,0,0,1,2,8};
    unsigned char l1[84]={0x04,0xe1,0x51,0xf1}; unsigned char l2[84]; memcpy(l2,l1,84); l2[1]=0xcf;
    static const unsigned char t49b[]={0x04,0x9b,0x03,0xf0,0,0};
    run("SetCANMicomRecv",c115,11,0,"2D 0x115 no-route compass");
    run("SetCANMicomRecv",c123,11,1,"2D 0x123");
    run("SetCANMicomRecv",c1e7,11,2,"2D 0x1E7");
    run("SetCANMicomRecv",c507,11,3,"2D 0x507 list");
    run("SetCANMicomRecv",c3ca,11,4,"2D 0x3CA list");
    run("SetCANMicomRecv",nr2,11,5,"2D 0x227 no route");
    run("SetCANMicomRecv",pc2,11,-1,"2D 0x227 precond status 2 (passes)");
    run("SetCANMicomRecv",c558,11,-1,"2D 0x558 precond distance (passes)");
    run("SetCANTPMicomRecv",t49b,6,6,"2D TP 0x49B text");
    run("SetCANTPMicomRecv",l1,84,7,"2D TP 0x4E1 lanes");
    run("SetCANTPMicomRecv",l2,84,8,"2D TP 0x4CF lanes");
    run("SetCANMicomRecv",compass,11,-1,"3D-High 0x4CC on a 2D car (passes)");
    run("SetCANTPMicomRecv",c115,11,-1,"0x115 via the TP method (passes)");
    printf(fails?"FAILED: %d\n":"ALL PASS\n",fails); return fails?1:0; }
  run("SetCANMicomRecv",compass,11,0,"0x4CC compass");
  run("SetCANMicomRecv",lanep,11,1,"0x640 lane-point distance");
  run("SetCANMicomRecv",dest,11,2,"0x4E8 destination");
  run("SetCANMicomRecv",list,11,3,"0x63E list clear");
  run("SetCANMicomRecv",pat,11,4,"0x642 pattern");
  run("SetCANMicomRecv",noroute,11,5,"0x0C7 no route");
  run("SetCANMicomRecv",route,11,-1,"0x0C7 other payload (passes)");
  run("SetCANMicomRecv",adas,11,-1,"0x486 ADAS map (passes)");
  run("SetCANMicomRecv",cam,11,-1,"0x641 speed camera (passes)");
  run("SetCANTPMicomRecv",lane,84,6,"TP 0x680 lanes");
  run("SetCANTPMicomRecv",lane2,84,7,"TP 0x681 lanes");
  run("SetCANTPMicomRecv",txt,7,8,"TP 0x6E7 text");
  run("SetCANTPMicomRecv",isla_tp,7,-1,"TP 0x645 (passes)");
  run("SetCANTPMicomRecv",compass,11,-1,"0x4CC via the TP method (passes)");
  run("SetCANMicomRecv",lane,84,-1,"0x680 via the 8-byte method (passes)");
  run("SetCCANMicomRecv",compass,11,-1,"other method SetCCANMicomRecv (passes)");
  run("SetCANMicomRecv",compass,2,-1,"truncated payload (passes)");
  { void *qs=fa("SetCANMicomRecv",15), *s2=fa("04cc",4); unsigned char qv[16]={0}; qvqs(qv,&s2);
    int g=probe(&qs,qv); printf("  %s %-40s -> %2d (want -1)\n",g==-1?"PASS":"FAIL","QVariant(QString) argument (passes)",g); if (g!=-1) fails++; }
  { unsigned char m[64]; memset(m,0xAA,sizeof m); mc(m); md(m); printf("  PASS QDBusMessage() + ~QDBusMessage() (the empty reply)\n"); }
  printf(fails?"FAILED: %d\n":"ALL PASS\n",fails); return fails?1:0; }
