//
//  UBWidgetsController.h
//  
//
//  Created by Felix Hageloh on 2/12/15.
//
//

#import <Cocoa/Cocoa.h>
@class UBScreensController;
@class UBPreferencesController;

@interface UBWidgetsController : NSController

- (id)initWithMenu:(NSMenu*)menu
           screens:(UBScreensController*)screens
       preferences:(UBPreferencesController*)preferences;
- (void)renderState:(NSDictionary*)state;
- (NSArray*)widgetsForScripting;
- (void)reloadWidget:(NSString*)widgetId;

@end
