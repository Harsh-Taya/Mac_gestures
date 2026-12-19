// PrivateFrameworks.h
// Describes Apple's private MultitouchSupport and DisplayServices frameworks so Swift can use them.
// These definitions come from community reverse-engineering, not Apple docs.

typedef struct { float x; float y; } MTPoint;
typedef struct { MTPoint position; MTPoint velocity; } MTVector;

// One finger on the trackpad, as reported each frame (about 100 times a second)
typedef struct {
    int frame;
    double timestamp;
    int identifier;       // stays the same while the same finger stays down
    int state;            // 3 = just touched, 4 = touching, 5 = lifting, 7 = gone
    int fingerId;
    int handId;
    MTVector normalized;  // position from 0 to 1 across the pad (x: left->right, y: bottom->top)
    float size;
    int zero1;
    float angle;
    float majorAxis;
    float minorAxis;
    MTVector absolute;    // position in millimetres
    int zero2;
    int zero3;
    float density;
} MTTouch;

typedef void *MTDeviceRef;

// Function called with all the fingers on the pad, every frame
typedef int (*MTContactCallbackFunction)(MTDeviceRef device, MTTouch *touches,
                                         int numTouches, double timestamp, int frame);

// Shapes of the MultitouchSupport functions we look up at runtime
typedef MTDeviceRef (*MTDeviceCreateDefaultFn)(void);
typedef void (*MTRegisterContactFrameCallbackFn)(MTDeviceRef device, MTContactCallbackFunction callback);
typedef void (*MTUnregisterContactFrameCallbackFn)(MTDeviceRef device, MTContactCallbackFunction callback);
typedef void (*MTDeviceStartFn)(MTDeviceRef device, int mode);
typedef void (*MTDeviceStopFn)(MTDeviceRef device);

// Shapes of the DisplayServices functions (built-in screen brightness, 0 to 1)
typedef int (*DSGetBrightnessFn)(unsigned int display, float *brightness);
typedef int (*DSSetBrightnessFn)(unsigned int display, float brightness);
