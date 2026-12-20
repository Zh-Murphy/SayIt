#include "RimeHost.h"
#include <rime_api.h>
#include <rime_levers_api.h>
#include <stdlib.h>
#include <string.h>

// One instance per keyboard process. Serialize all calls on the keyboard worker queue.
static RimeApi *api;
static RimeSessionId session;
static char *items[48];
static char *committed;
static int selected;
static void clear_choices(void) {
    for (size_t i=0; i<48; ++i) {free(items[i]); items[i]=NULL;}
}
static int storage_ready;
int si_open(const char *shared, const char *user, const char *prebuilt, int deploy) {
    if (session) return 1;
    RIME_STRUCT(RimeTraits,t);
    t.app_name="rime.sayit";
    t.distribution_name="SayIt"; t.distribution_code_name="sayit"; t.distribution_version="1";
    t.shared_data_dir=shared; t.user_data_dir=user;
    t.prebuilt_data_dir=prebuilt; t.staging_dir=prebuilt;
    t.min_log_level=2; t.log_dir="";
    if(!api){
        api=rime_get_api();
        api->setup(&t);
        api->initialize(&t);
        api->deployer_initialize(&t);
        storage_ready = api->run_task("installation_update");
    }
    if(deploy) {
        if(api->start_maintenance(1)) api->join_maintenance_thread();
    }
    session=api->create_session();
    return session && api->select_schema(session,"rime_ice");
}
static RimeLeversApi *levers(void) {
    if(!api || !storage_ready) return NULL;
    RimeModule *m=api->find_module("levers");
    return m && m->get_api ? (RimeLeversApi*)m->get_api() : NULL;
}
// No session may own the LevelDB handle during a restore or backup.
void si_pause(void) {
    if(session)api->destroy_session(session);
    session=0;
    selected=0;
    clear_choices();
}
int si_resume(const char *schema,int traditional,int emoji,int single,int wide,int ascii_punct) {
    if(!api) return 0;
    if(!session) session=api->create_session();
    if(!session || !api->select_schema(session,schema)) return 0;
    api->set_option(session,"traditionalization",traditional);
    api->set_option(session,"emoji",emoji);
    api->set_option(session,"search_single_char",single);
    api->set_option(session,"full_shape",wide);
    api->set_option(session,"ascii_punct",ascii_punct);
    return 1;
}
int si_restore(const char *file) {
    RimeLeversApi *l=levers();
    return !session && l && l->restore_user_dict(file);
}
const char *si_backup(void) {
    static char path[4096];
    RimeLeversApi *l=levers();
    if(session || !l || !l->backup_user_dict("rime_ice")) return NULL;
    api->get_user_data_sync_dir(path,sizeof(path));
    return path;
}
size_t si_type(const char *pinyin) {
    if(!session) return 0;
    clear_choices();
    size_t length=strlen(pinyin);
    if (length==0 || strspn(pinyin,"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'/.+-*()^%=;`")!=length) return 0;
    const char *prior=api->get_input(session);
    size_t old=prior ? strlen(prior) : 0;
    if (!selected && length==old+1 && (!old || !memcmp(prior,pinyin,old)) && strspn(pinyin,"abcdefghijklmnopqrstuvwxyz")==length) {
        if(!api->process_key(session,pinyin[old],0))return 0;
    } else {
        api->clear_composition(session);
        if(!api->set_input(session,pinyin))return 0;
    }
    selected=0;
    RimeCandidateListIterator iter={0};
    size_t n=0;
    if(api->candidate_list_begin(session,&iter)){
        while(n<48 && api->candidate_list_next(&iter)){
            if(iter.candidate.text) items[n++]=strdup(iter.candidate.text);
        }
        api->candidate_list_end(&iter);
    }
    return n;
}
const char *si_choice(size_t index){return index<48 ? items[index]:NULL;}
const char *si_select(size_t index) {
    free(committed); committed=NULL;
    if(!session || !si_choice(index) || !api->select_candidate(session,index))return NULL;
    selected=1;
    RIME_STRUCT(RimeCommit,result);
    if(api->get_commit(session,&result)){
        if(result.text) committed=strdup(result.text);
        api->free_commit(&result);
    }
    return committed;
}
const char *si_pending(void) { return session ? api->get_input(session):NULL; }
void si_end(void){
    clear_choices(); free(committed);committed=NULL;
    if(session)api->destroy_session(session);
    session=0;
    if(api)api->finalize();
    api=NULL;
}
