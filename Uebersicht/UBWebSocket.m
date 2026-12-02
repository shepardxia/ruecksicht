//
//  UBWebSocket.m
//  
//
//  Created by Felix Hageloh on 24/1/16.
//
//

#import "UBWebSocket.h"

@implementation UBWebSocket {
    NSMutableArray* queuedMessages;
    SRWebSocket* ws;
    NSURL* url;
    NSArray<NSString*>* protocols;
}


+ (instancetype)sharedSocket {
    static UBWebSocket* sharedSocket = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sharedSocket = [[self alloc] init];
    });
    return sharedSocket;
}

- (id)init {

    if (self = [super init]) {
        queuedMessages = [[NSMutableArray alloc] init];
    }
    return self;
}

- (void)sendAction:(NSString*)type withPayload:(id)payload
{
    NSData* json = [NSJSONSerialization dataWithJSONObject:@{@"type": type, @"payload": payload} options:0 error:nil];
    NSString* message = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
    if (!message) return;
    if (ws && ws.readyState == SR_OPEN) {
        [ws send:message];
    } else {
        [queuedMessages addObject: message];
    }
}

- (void)open:(NSURL*)aUrl sessionToken:(NSString*)token
{
    if (ws) return;
    url = aUrl;
    protocols = @[@"ws", [@"ub-token." stringByAppendingString:token]];
    [self connect];
}

- (void)connect
{
    if (ws || !url) return;
    ws = [[SRWebSocket alloc] initWithURL:url protocols:protocols];
    ws.delegate = self;
    [ws open];
}

- (void)close
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(connect) object:nil];
    url = nil;
    protocols = nil;
    ws.delegate = nil;
    [ws close];
    ws = nil;
}

- (void)disconnected:(SRWebSocket*)socket
{
    if (socket != ws) return;
    ws.delegate = nil;
    [ws close];
    ws = nil;
    [self performSelector:@selector(connect) withObject:nil afterDelay:0.1];
}

- (void)webSocketDidOpen:(SRWebSocket *)webSocket
{
    if (webSocket != ws) return;
    for (id message in queuedMessages) {
        [ws send:message];
    }
    
    [queuedMessages removeAllObjects];
}

- (void)webSocket:(SRWebSocket *)webSocket didReceiveMessage:(id)message
{
    if (webSocket != ws || ![message isKindOfClass:NSString.class]) return;
    id event = [NSJSONSerialization JSONObjectWithData:[message dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if ([event isKindOfClass:NSDictionary.class] && [event[@"type"] isEqual:@"STATE"] &&
        [event[@"payload"] isKindOfClass:NSDictionary.class] && self.onState) {
        self.onState(event[@"payload"]);
    }
}

- (void)webSocket:(SRWebSocket *)webSocket didFailWithError:(NSError *)error
{
    [self disconnected:webSocket];
}

- (void)webSocket:(SRWebSocket *)webSocket
    didCloseWithCode:(NSInteger)code
    reason:(NSString *)reason
    wasClean:(BOOL)wasClean
{
    [self disconnected:webSocket];
}

@end
