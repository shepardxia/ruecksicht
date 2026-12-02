//
//  UBScreensMenuController.m
//  
//
//  Created by Felix Hageloh on 8/11/15.
//
//

#import "UBScreensController.h"
#import "UBWebSocket.h"

@implementation UBScreensController

- (id)init
{
    self = [super init];
    if (self) {
        _screens = @{};
        _sortedScreens = @[];
        
        [[NSNotificationCenter defaultCenter]
            addObserver: self
            selector: @selector(handleScreenChange:)
            name: NSApplicationDidChangeScreenParametersNotification
            object: nil
        ];
    }
    
    return self;
}


- (void)syncScreens
{
    NSMutableDictionary* names = [NSMutableDictionary dictionary];
    NSMutableArray* ids = [NSMutableArray array];
    NSCountedSet* counts = [NSCountedSet set];

    for (NSScreen* screen in NSScreen.screens) {
        NSNumber* screenId = screen.deviceDescription[@"NSScreenNumber"];
        NSString* name = screen.localizedName ?: [NSString stringWithFormat:@"Display %lu", (unsigned long)ids.count];
        [counts addObject:name];
        NSUInteger count = [counts countForObject:name];
        names[screenId] = count == 1 ? name : [NSString stringWithFormat:@"%@ (%lu)", name, (unsigned long)count];
        [ids addObject:screenId];
    }
    _screens = [names copy];
    _sortedScreens = [ids copy];
    [[UBWebSocket sharedSocket] sendAction:@"SCREENS_DID_CHANGE" withPayload:_sortedScreens];
}

- (void)handleScreenChange:(id)sender 
{
    [self 
       performSelector:@selector(syncScreens)
       withObject:NULL
       afterDelay:0
    ];
}

@end
