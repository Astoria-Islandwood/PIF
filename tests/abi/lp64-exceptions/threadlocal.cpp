#ifdef __cplusplus
thread_local int value;
#else
_Thread_local int value;
#endif
int *address(void) { return &value; }
