/* Compile only. Valid C++ in every data model, because long and long long are
   distinct types. It fails if a tool has rewritten one into the other.
   With ONE_OVERLOAD it is valid even then. */
int which(long) { return 1; }
#ifndef ONE_OVERLOAD
int which(long long) { return 2; }
#endif
