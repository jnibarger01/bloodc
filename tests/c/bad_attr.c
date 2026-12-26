// expect: attribute 'scalar_storage_order' is not supported
struct __attribute__((scalar_storage_order("big-endian"))) S { int x; };
