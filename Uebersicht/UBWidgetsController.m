//
//  UBWidgetsController.m
//  
//
//  Created by Felix Hageloh on 2/12/15.
//
//

#import "UBWidgetsController.h"
#import "UBScreensController.h"
#import "UBWebSocket.h"
#import "UBWidgetForScripting.h"
#import "UBPreferencesController.h"
#import "UBMenu.h"

@implementation UBWidgetsController {
    NSDictionary* widgets;
    NSDictionary* displaySettings;
    NSArray<NSString*>* widgetIds;
    UBScreensController* screensController;
    UBPreferencesController* preferences;
    NSMenu* mainMenu;
    NSInteger currentIndex;
    NSImage* statusIconVisible;
    NSImage* statusIconHidden;
}

static NSInteger const WIDGET_MENU_ITEM_TAG = 42;

- (id)initWithMenu:(NSMenu*)menu
           screens:(UBScreensController*)screens
       preferences:(UBPreferencesController*)prefs
{
    self = [super init];
    
    
    if (self) {

        mainMenu = menu;
        screensController = screens;
        preferences = prefs;
        
        currentIndex = [self indexOfWidgetMenuItems:menu];
        [menu insertItem:[NSMenuItem separatorItem] atIndex:currentIndex];
        currentIndex++;
        NSMenuItem* header = [[NSMenuItem alloc] init];
        [header setTitle:@"Widgets"];
        [header setState:0];
        [mainMenu insertItem:header atIndex:currentIndex];
        currentIndex++;
        [menu insertItem:[NSMenuItem separatorItem] atIndex:currentIndex];
        
       
        statusIconVisible = [[NSBundle mainBundle]
            imageForResource:@"widget-status-visible"
        ];
        [statusIconVisible setTemplate:YES];
        
        statusIconHidden = [[NSBundle mainBundle]
            imageForResource:@"widget-status-hidden"
        ];
    }
    
    return self;
}


- (void)renderState:(NSDictionary*)state
{
    widgets = state[@"widgets"];
    displaySettings = state[@"settings"];
    widgetIds = [widgets.allKeys sortedArrayUsingSelector:@selector(compare:)];
    for (NSMenuItem *item in [mainMenu itemArray]) {
        if (item.tag == WIDGET_MENU_ITEM_TAG) {
            [mainMenu removeItem: item];
        }
    }
    
    for (NSString* widgetId in widgetIds.reverseObjectEnumerator) {
        [self renderWidget:widgetId inMenu:mainMenu];
    }
}


- (void)renderWidget:(NSString*)widgetId inMenu:(NSMenu*)menu
{
    NSMenuItem* newItem = [[NSMenuItem alloc] init];
    
    [newItem setTitle:widgetId];
    [newItem setRepresentedObject:widgetId];
    [newItem setTag:WIDGET_MENU_ITEM_TAG];
    
    [newItem
        setImage:[self isWidgetVisible:widgetId]
            ? statusIconVisible
            : statusIconHidden
    ];
    
    
    NSMenu* widgetMenu = [[NSMenu alloc] init];
    [widgetMenu setAutoenablesItems: NO];
    [widgetMenu insertItem:[NSMenuItem separatorItem] atIndex:0];
    [self addHideOptionToMenu:widgetMenu forWidget:widgetId];
    [self addBackgroundOptionToMenu:widgetMenu forWidget:widgetId];
    
    [self
        addScreens: [screensController screens]
        toWidgetMenu: widgetMenu
        forWidget: widgetId
     ];
    
    [self addSelectedScreensOptionToMenu:widgetMenu forWidget:widgetId];
    [widgetMenu insertItem:[NSMenuItem separatorItem] atIndex:0];
    
    [self addMainScreenOptionToMenu:widgetMenu forWidget:widgetId];
    [self addAllScreensOptionToMenu:widgetMenu forWidget:widgetId];
    
    
    [self addEditMenuItemToMenu:widgetMenu forWidget:widgetId];
    [widgetMenu insertItem:[NSMenuItem separatorItem] atIndex:1];
    
    
    [newItem setSubmenu:widgetMenu];
    [menu insertItem:newItem atIndex:currentIndex];
}

- (void)addEditMenuItemToMenu:(NSMenu*)menu forWidget:(NSString*)widgetId
{
    NSMenuItem* item = [[NSMenuItem alloc]
        initWithTitle: @"Edit..."
        action: @selector(editWidget:)
        keyEquivalent: @""
    ];
    [item setRepresentedObject:widgetId];
    [item setTarget:self];
    [menu insertItem:item atIndex:0];

}

- (void)addMainScreenOptionToMenu:(NSMenu*)menu forWidget:(NSString*)widgetId
{
    NSMenuItem* item = [[NSMenuItem alloc]
        initWithTitle: @"Show on main display"
        action: @selector(showOnMainScreen:)
        keyEquivalent: @""
    ];
    NSDictionary* settings = displaySettings[widgetId];
    [item setTarget:self];
    [item setRepresentedObject:widgetId];
    [item setState:[settings[@"showOnMainScreen"] boolValue]];
    [menu insertItem:item atIndex:0];
}


- (void)addAllScreensOptionToMenu:(NSMenu*)menu forWidget:(NSString*)widgetId
{
    NSMenuItem* item = [[NSMenuItem alloc]
        initWithTitle: @"Show on all screens"
        action: @selector(showOnAllScreens:)
        keyEquivalent: @""
    ];
    NSDictionary* settings = displaySettings[widgetId];
    [item setTarget:self];
    [item setRepresentedObject:widgetId];
    [item setState:[settings[@"showOnAllScreens"] boolValue]];
    [menu insertItem:item atIndex:0];
}

- (void)addHideOptionToMenu:(NSMenu*)menu forWidget:(NSString*)widgetId
{
    NSMenuItem* item = [[NSMenuItem alloc]
        initWithTitle: @"Hide widget"
        action: @selector(toggleHidden:)
        keyEquivalent: @""
    ];
    
    NSDictionary* settings = displaySettings[widgetId];
    [item setTarget:self];
    [item setRepresentedObject:widgetId];
    [item setState:[settings[@"hidden"] boolValue]];
    [menu insertItem:item atIndex:0];
}

- (void)addSelectedScreensOptionToMenu:(NSMenu*)menu
                             forWidget:(NSString*)widgetId
{
    NSMenuItem* item = [[NSMenuItem alloc] init];
    NSDictionary* settings = displaySettings[widgetId];
    
    [item setTitle:@"Show on selected screens:"];
    [item setState:[settings[@"showOnSelectedScreens"] boolValue]];
    [item setEnabled:NO];
    [menu insertItem:item atIndex:0];
}

- (void)addBackgroundOptionToMenu:(NSMenu*)menu
                        forWidget:(NSString*)widgetId
{
    NSMenuItem* item = [[NSMenuItem alloc]
        initWithTitle: @"Send to background"
        action: @selector(toggleBackground:)
        keyEquivalent: @""
    ];
    NSDictionary* settings = displaySettings[widgetId];
    [item setTarget:self];
    [item setRepresentedObject:widgetId];
    [item setState: preferences.enableInteraction
        ? [settings[@"inBackground"] boolValue]
        : YES
    ];
    [item setEnabled: preferences.enableInteraction];
    [menu insertItem:item atIndex:0];
}

- (void)addScreens:(NSDictionary*)screens
      toWidgetMenu:(NSMenu*)menu
      forWidget:(NSString*)widgetId
{
    NSString *title;
    NSMenuItem *newItem;
    NSString *name;
    NSArray* widgetScreens = displaySettings[widgetId][@"screens"];
    
    newItem = [NSMenuItem separatorItem];
    [menu insertItem:newItem atIndex:0];
    
    int i = 0;
    for(NSNumber* screenId in screensController.sortedScreens) {
        name = screens[screenId];
        title = [NSString stringWithFormat:@"Show on %@", name];
        newItem = [[NSMenuItem alloc]
            initWithTitle: title
            action: @selector(toggleScreen:)
            keyEquivalent: @""
        ];
        
        [newItem setTarget:self];
        [newItem
            setRepresentedObject: @{
                @"screenId": screenId,
                @"widgetId": widgetId
            }
        ];
        
        if ([widgetScreens containsObject:screenId]) {
            [newItem setState:YES];
        }
        [menu insertItem:newItem atIndex:i];
        i++;
    }
}

- (BOOL)isWidgetVisible:(NSString*)widgetId
{
    NSDictionary* settings = displaySettings[widgetId];
    BOOL isVisible = NO;
    if ([settings[@"hidden"] boolValue]) {
        isVisible = NO;
    } else if ([settings[@"showOnAllScreens"] boolValue]) {
        isVisible = YES;
    } else if ([settings[@"showOnMainScreen"] boolValue]) {
        isVisible = YES;
    } else if ([settings[@"showOnSelectedScreens"] boolValue]) {
        NSMutableSet *intersection = [NSMutableSet
            setWithArray: settings[@"screens"]
        ];
        
        [intersection
            intersectSet:[NSSet setWithArray:[screensController sortedScreens]]
        ];
    
        isVisible = [intersection count] > 0;
     }
    
    return isVisible;
}


-(NSInteger)indexOfWidgetMenuItems:(NSMenu*)menu
{
    for (NSMenuItem* item in [menu itemArray]) {
        if ([item.identifier isEqualToString:UBWidgetSectionAnchor]) {
            return [menu indexOfItem:item];
        }
    }
    return [menu numberOfItems];
}


- (void)showOnAllScreens:(id)sender
{
    NSString* widgetId = [(NSMenuItem*)sender representedObject];
    
    [[UBWebSocket sharedSocket]
        sendAction: @"WIDGET_SET_TO_ALL_SCREENS"
        withPayload: widgetId
    ];
}

- (void)showOnMainScreen:(id)sender
{
    NSString* widgetId = [(NSMenuItem*)sender representedObject];
    
    [[UBWebSocket sharedSocket]
        sendAction: @"WIDGET_SET_TO_MAIN_SCREEN"
        withPayload: widgetId
    ];
}

- (void)toggleHidden:(id)sender
{
    NSString* widgetId = [(NSMenuItem*)sender representedObject];
    NSDictionary* settings = displaySettings[widgetId];
    BOOL isHidden = [settings[@"hidden"] boolValue];
    
    [[UBWebSocket sharedSocket]
        sendAction: isHidden ? @"WIDGET_SET_TO_SHOW" : @"WIDGET_SET_TO_HIDE"
        withPayload: widgetId
    ];
}

- (void)toggleBackground:(id)sender
{
    NSString* widgetId = [(NSMenuItem*)sender representedObject];
    NSDictionary* settings = displaySettings[widgetId];
    BOOL inBackground = [settings[@"inBackground"] boolValue];
    
    [[UBWebSocket sharedSocket]
        sendAction: inBackground
            ? @"WIDGET_SET_TO_FOREGROUND"
            : @"WIDGET_SET_TO_BACKGROUND"
        withPayload: widgetId
    ];
}

- (void)toggleScreen:(id)sender
{
    NSMenuItem* menuItem = (NSMenuItem*)sender;
    NSDictionary* data = [menuItem representedObject];
    NSNumber* screenId = data[@"screenId"];
    NSDictionary* widgetSettings = displaySettings[data[@"widgetId"]];
    NSString* message;
    
    if ([(NSArray*)widgetSettings[@"screens"] containsObject:screenId]) {
        message = @"SCREEN_DESELECTED_FOR_WIDGET";
    } else {
        message = @"SCREEN_SELECTED_FOR_WIDGET";
    }
    
    [[UBWebSocket sharedSocket]
        sendAction: message
        withPayload: @{
            @"id": data[@"widgetId"],
            @"screenId": screenId
        }
    ];
}

- (void)editWidget:(id)sender
{
    NSString* widgetId = [(NSMenuItem*)sender representedObject];
    NSString* filePath = widgets[widgetId][@"filePath"];
    
    if (![[NSWorkspace sharedWorkspace] openFile:filePath]) {
        NSString* message = @"Please configure an app to edit .%@ files";
        [self
            notifyUser: [NSString
                stringWithFormat: message, [filePath pathExtension]
            ]
            withTitle: @"No Editor Configured."
        ];
    }
}

- (void)reloadWidget:(NSString*)widgetId
{
    NSString* filePath = widgets[widgetId][@"filePath"];
    NSDictionary* attributes  = [NSDictionary
        dictionaryWithObjectsAndKeys: [NSDate date], NSFileModificationDate, nil
    ];
    [NSFileManager.defaultManager
        setAttributes: attributes
        ofItemAtPath:filePath
        error: NULL
    ];
}

- (void)notifyUser:(NSString*)message withTitle:(NSString*)title
{
    NSUserNotification *notification = [[NSUserNotification alloc] init];
    notification.title = title;
    notification.informativeText = message;
    
    [[NSUserNotificationCenter defaultUserNotificationCenter]
        deliverNotification:notification
    ];
}

- (NSArray*)widgetsForScripting
{
    NSMutableArray* allWidgets = [NSMutableArray array];
    for (NSString* widgetId in widgetIds) {
        [allWidgets addObject: [[UBWidgetForScripting alloc]
                initWithId: widgetId
                andSettings: displaySettings[widgetId]
            ]
        ];
    }
    return allWidgets;
}


@end
