// expect: this form of '#pragma scalar_storage_order' is not supported
#pragma scalar_storage_order big-endian
struct s { int x; };
