#pragma once
#include <math.h>
// Shared by the permanent gamma filter and the temporary compositor filter.
static inline double ChannelGain(double amount, double midpoint) {
    if (amount<=0) return 1;
    if (amount>=1 || midpoint<=0) return 0;
    if (midpoint>=1) return 1;
    return pow(1-amount, log(.5)/log1p(-midpoint));
}
