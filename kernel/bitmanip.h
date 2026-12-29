/* Inclusive bit range within a 32-bit word. */
#define bit_mask(start, end) ((~0u >> (31u - ((end) - (start)))) << (start))
#define bit_value(v, start, end) (((v) & bit_mask((start), (end))) >> (start))
