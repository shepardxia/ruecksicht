//
//  UBWebSocket.h
//  
//
//  Created by Felix Hageloh on 24/1/16.
//
//

#import <Foundation/Foundation.h>
#import <SocketRocket/SRWebSocket.h>

@interface UBWebSocket : NSObject <SRWebSocketDelegate>

+ (instancetype)sharedSocket;
- (void)open:(NSURL*)aUrl sessionToken:(NSString*)token;
- (void)close;
- (void)sendAction:(NSString*)type withPayload:(id)payload;
@property (nonatomic, copy) void (^onState)(NSDictionary* state);

@end
