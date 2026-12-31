#import <Foundation/Foundation.h>
#import "../Shared/LMGPU.h"
int main(void)
{
    NSAutoreleasePool *p = [[NSAutoreleasePool alloc] init];
    const LMGPUInfo *g = LMGPUProbe();
    printf("renderer: %s | vendor: %s | version: %s\n", g->renderer, g->vendor, g->version);
    printf("accelerated %d, fp %d, ycbcr %d, rect %d, multitex %d, maxRect %d, vram %d MB\n", g->accelerated, g->fragmentProgram, g->ycbcr, g->rectangle, g->multitexture, g->maxRect, g->vramMB);
    printf("tier %c, max video height %d: %s\n", 'A' + (int)g->tier, g->maxVideoHeight, g->why);
    [p release];
    return 0;
}
