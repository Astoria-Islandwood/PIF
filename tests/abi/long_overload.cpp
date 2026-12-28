/* Compile only. Valid C++ in every data model, because long and long long are
   distinct types. It fails if a tool has rewritten one into the other. */
int which(long) { return 1; }
int which(long long) { return 2; }
