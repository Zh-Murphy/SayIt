#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <string.h>
#include "RimeHost.h"
static double t(void){return (double)clock_gettime_nsec_np(CLOCK_UPTIME_RAW)/1000000.;}
static int cmp(const void *a,const void *b){double d=*(double*)a-*(double*)b;return d<0?-1:d>0;}
int main(int argc,char **argv){
  double start=t(),ms[5000]; int count=0;
  if(argc!=3||!si_open(argv[1],argv[2],argv[1],0))return 2;
  printf("open %.2fms\n",t()-start);
  const char *phrases[]={"nihao","woxiangyao","mign tian","yuyinshurufa","jintiantianqihenhao","womenshenmeshihouquchifan","zhongguo","zaijian"};
  for(int pass=0;pass<15;pass++)for(size_t q=0;q<sizeof(phrases)/sizeof(*phrases);q++){
    char buf[80]={0}; size_t j=0;
    for(const char *s=phrases[q];*s;s++){
      if(*s==' ')continue;
      buf[j++]=*s;
      start=t();
      size_t n=si_type(buf);
      ms[count++]=t()-start;
      if(!s[1] && pass==0)printf("%s: %s\n",buf,n?si_choice(0):"-");
    }
    if(!si_select(0))return 3;
  }
  qsort(ms,count,sizeof(double),cmp);
  printf("n=%d p50 %.3fms p95 %.3fms p99 %.3fms max %.3fms\n",count,ms[count/2],ms[count*95/100],ms[count*99/100],ms[count-1]);si_end();
}
