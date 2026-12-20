#include <stdlib.h>
#include "RimeHost.h"
#include <stdio.h>
#include <string.h>
int main(int argc, char **argv) {
    if(argc!=5 || !si_open(argv[1],argv[2],argv[3],atoi(argv[4])))return 2;
    const char *inputs[]={"nihao","zhongguo","yuyinshuru","woxiangyao","shurufa"};
    for(int i=0;i<5;++i){
        size_t n=si_type(inputs[i]);
        printf("%s: %zu candidates ",inputs[i],n);
        if(!n)return 3;
        for(int j=0;j<3 && j<n;++j)printf("%s ",si_choice(j));
        const char *s=si_select(0);
        printf("=> %s\n",s?s:"-");
        if(!s)return 4;
    }
    si_end();
    return 0;
}
