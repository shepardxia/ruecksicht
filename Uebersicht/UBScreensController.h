//
//  UBScreensMenuController.h
//  
//
//  Created by Felix Hageloh on 8/11/15.
//
//

#import <Foundation/Foundation.h>

@interface UBScreensController : NSObject

@property (nonatomic, readonly) NSDictionary<NSNumber*, NSString*>* screens;
@property (nonatomic, readonly) NSArray<NSNumber*>* sortedScreens;

- (void)syncScreens;

@end
