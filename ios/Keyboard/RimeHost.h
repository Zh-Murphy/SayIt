#ifdef __OBJC__
#include <notify.h>
#endif
#include <stddef.h>
int si_open(const char *shared, const char *user, const char *prebuilt, int deploy);
size_t si_type(const char *pinyin);
const char *si_choice(size_t index);
const char *si_select(size_t index);
const char *si_pending(void);
void si_end(void);

void si_pause(void);
int si_resume(const char *,int,int,int,int,int);
int si_restore(const char *);
const char *si_backup(void);
