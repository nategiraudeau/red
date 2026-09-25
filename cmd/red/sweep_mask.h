#pragma once
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>

static inline double RedSweepSmooth(double t) {t=fmax(0,fmin(1,t));return t*t*(3-2*t);}
typedef struct {double width,height,viewportHeight,ox,oy,radius,channelRadius,band,settle,blurFrontRadius,blurRearRadius;} RedSweepGeometry;
static inline RedSweepGeometry RedSweepRead(NSDictionary *f) {
    return (RedSweepGeometry){[f[@"viewportWidth"] doubleValue],[f[@"height"] doubleValue],
        [f[@"viewportHeight"] doubleValue],[f[@"originX"] doubleValue],[f[@"originY"] doubleValue],
        [f[@"radius"] doubleValue],[f[@"channelRadius"] doubleValue],[f[@"band"] doubleValue],[f[@"settleProgress"] doubleValue],[f[@"blurFrontRadius"] doubleValue],[f[@"blurRearRadius"] doubleValue]};
}
static inline double RedSweepSample(RedSweepGeometry g,BOOL blur,double x,double y) {
    double distance=hypot(x-g.ox,y-g.oy),radius=g.channelRadius-g.width*.08;
    if(blur) {
        double v=(y-g.oy)/(g.height*.5);
        double band=g.band*(.25+.75*sqrt(fmax(0,1-v*v)));
        // The front travels with the crest; the rear clears at residual speed.
        double front=g.blurFrontRadius+band;
        double rear=g.blurRearRadius-1.6*band;
        double feather=g.width*.45;
        return fmin(RedSweepSmooth(.5+(front-distance)/feather),
                    RedSweepSmooth(.5+(distance-rear)/feather));
    }
    if(g.settle>=1) return 1;

    return RedSweepSmooth((radius-distance)/(g.width*.45));
}
static inline double RedSweepAlpha(NSDictionary *f,BOOL blur,double x,double y) {
    return RedSweepSample(RedSweepRead(f),blur,x,y);
}
// Only include inputs used by this effect. The channel stays stationary while
// the residual blur moves, and opaque channel coverage needs no further texture.
static inline BOOL RedSweepSameMask(RedSweepGeometry a,RedSweepGeometry b,BOOL blur) {
    if(!blur && a.settle>=1 && b.settle>=1) return YES;
    if(a.width!=b.width || a.viewportHeight!=b.viewportHeight || a.ox!=b.ox || a.oy!=b.oy) return NO;
    return blur ? a.height==b.height && a.band==b.band && a.blurFrontRadius==b.blurFrontRadius && a.blurRearRadius==b.blurRearRadius
        : a.channelRadius==b.channelRadius && (a.settle>=1)==(b.settle>=1);
}
// One renderer per effect surface. Cache geometry, retaining the exact texture
// dimensions, sample positions, arithmetic and RGBA format of the original mask.
@interface RedSweepMaskLayer : CALayer {
    CGContextRef _context;
    NSMutableData *_distances;
    NSMutableData *_bands;
    RedSweepGeometry _geometry;
    BOOL _hasGeometry;
    BOOL _hasFrame;
    BOOL _lastBlur;
    RedSweepGeometry _lastFrame;
    CGSize _lastSize;
}
- (BOOL)updateFrame:(NSDictionary *)frame blur:(BOOL)blur size:(CGSize)size;
@end
@implementation RedSweepMaskLayer
- (BOOL)updateFrame:(NSDictionary *)frame blur:(BOOL)blur size:(CGSize)size {
    if(!CGSizeEqualToSize(self.bounds.size,size)) self.frame=(CGRect){CGPointZero,size};
    RedSweepGeometry g=RedSweepRead(frame);
    // Handoff ticks change filter gains but often reuse the same mask geometry.
    if(_hasFrame && _lastBlur==blur && CGSizeEqualToSize(_lastSize,size) && RedSweepSameMask(_lastFrame,g,blur)) return YES;
    if(!blur && g.settle>=1) {
        self.contents=nil;self.backgroundColor=NSColor.whiteColor.CGColor;
        _lastSize=size;_lastFrame=g;_lastBlur=blur;_hasFrame=YES;return YES;
    }
    const size_t width=160;
    size_t height=(size_t)fmax(32,fmin(256,round(width*size.height/fmax(1,size.width))));
    BOOL resized=!_context || CGBitmapContextGetHeight(_context)!=height;
    if(resized) {
        if(_context) CGContextRelease(_context);
        CGColorSpaceRef color=CGColorSpaceCreateDeviceRGB();
        _context=CGBitmapContextCreate(NULL,width,height,8,width*4,color,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(color);if(!_context) return NO;
    }
    if(resized || !_hasGeometry || g.width!=_geometry.width || g.viewportHeight!=_geometry.viewportHeight ||
       g.height!=_geometry.height || g.ox!=_geometry.ox || g.oy!=_geometry.oy || g.band!=_geometry.band) {
        _distances=[NSMutableData dataWithLength:width*height*sizeof(double)];
        _bands=[NSMutableData dataWithLength:height*sizeof(double)];
        double *distances=_distances.mutableBytes,*bands=_bands.mutableBytes;
        for(size_t y=0;y<height;y++) {
            double py=(y+.5)/height*g.viewportHeight;
            double v=(py-g.oy)/(g.height*.5);
            bands[y]=g.band*(.25+.75*sqrt(fmax(0,1-v*v)));
            for(size_t x=0;x<width;x++) {
                double px=(x+.5)/width*g.width;
                distances[y*width+x]=hypot(px-g.ox,py-g.oy);
            }
        }
        _geometry=g;_hasGeometry=YES;
    }
    const double *distances=_distances.bytes,*bands=_bands.bytes;
    uint8_t *pixels=CGBitmapContextGetData(_context);
    double radius=g.channelRadius-g.width*.08,feather=g.width*.45;
    for(size_t y=0;y<height;y++) {
        double front=g.blurFrontRadius+bands[y],rear=g.blurRearRadius-1.6*bands[y];
        for(size_t x=0;x<width;x++) {
            double distance=distances[y*width+x];
            double sample=blur ? fmin(RedSweepSmooth(.5+(front-distance)/feather),
                RedSweepSmooth(.5+(distance-rear)/feather)) : RedSweepSmooth((radius-distance)/feather);
            uint8_t alpha=(uint8_t)lround(255*sample);
            size_t i=(y*width+x)*4;pixels[i]=pixels[i+1]=pixels[i+2]=pixels[i+3]=alpha;
        }
    }
    CGImageRef image=CGBitmapContextCreateImage(_context);if(!image) return NO;
    self.backgroundColor=nil;self.contents=(__bridge id)image;
    self.magnificationFilter=kCAFilterLinear;CGImageRelease(image);
    _lastSize=size;_lastFrame=g;_lastBlur=blur;_hasFrame=YES;return YES;
}
- (void)dealloc {if(_context) CGContextRelease(_context);}
@end
static inline CALayer *RedSweepMask(NSDictionary *frame,BOOL blur,CGSize size) {
    RedSweepMaskLayer *mask=[RedSweepMaskLayer layer];
    return [mask updateFrame:frame blur:blur size:size] ? mask : nil;
}
