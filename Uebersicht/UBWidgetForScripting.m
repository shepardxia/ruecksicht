//
//  UBWidgetForScripting.m
//  Uebersicht
//
//  Created by Felix Hageloh on 7/1/17.
//  Copyright © 2017 tracesOf. All rights reserved.
//

#import "UBWidgetForScripting.h"
#import "UBWebSocket.h"
#import "UBAppDelegate.h"

@implementation UBWidgetForScripting

-(id)initWithId:(NSString*)widgetId andSettings:(NSDictionary*)settings
{
    self = [super init];
    if (self) {
        _id = widgetId;
        _hidden = [settings[@"hidden"] boolValue];
        _showOnAllScreens = [settings[@"showOnAllScreens"] boolValue];
        _showOnMainScreen = [settings[@"showOnMainScreen"] boolValue];
    }
    return self;
}

- (NSUniqueIDSpecifier *)objectSpecifier {

	return [[NSUniqueIDSpecifier alloc]
        initWithContainerClassDescription: (NSScriptClassDescription *)[NSApp
            classDescription
        ]
        containerSpecifier: nil
        key: @"widgets"
        uniqueID: self.id
    ];
}

- (void)setHidden:(BOOL)hidden
{
    if (_hidden == hidden) {
        return;
    }
    _hidden = hidden;
    [[UBWebSocket sharedSocket]
        sendAction: _hidden ? @"WIDGET_SET_TO_HIDE" : @"WIDGET_SET_TO_SHOW"
        withPayload: _id
    ];
}

- (void)setShowOnMainScreen:(BOOL)showOnMainScreen
{
    if (_showOnMainScreen == showOnMainScreen) {
        return;
    }
    _showOnMainScreen = showOnMainScreen;
    [[UBWebSocket sharedSocket]
        sendAction: @"WIDGET_SET_TO_MAIN_SCREEN"
        withPayload: _id
    ];
}

- (void)setShowOnAllScreens:(BOOL)showOnAllScreens
{
    if (_showOnAllScreens == showOnAllScreens) {
        return;
    }
    _showOnAllScreens = showOnAllScreens;
    [[UBWebSocket sharedSocket]
        sendAction: @"WIDGET_SET_TO_ALL_SCREENS"
        withPayload: _id
    ];
}

- (void)refresh:(NSScriptCommand*)command
{
    [[UBWebSocket sharedSocket]
        sendAction: @"WIDGET_WANTS_REFRESH"
        withPayload: _id
    ];
}

- (void)reload:(NSScriptCommand*)command
{
    [(UBAppDelegate*)NSApp.delegate reloadWidget: _id];
}

@end
