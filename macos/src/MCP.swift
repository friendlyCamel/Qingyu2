import Foundation
import CoreFoundation

typealias JObject = [String:Any]
enum QYProtocol {
    static let versions = ["2025-11-25","2025-06-18","2025-03-26","2024-11-05"]
    static let name = "io.github.friendlyCamel.Qingyu2-\(getuid())"
    static let tools:[JObject] = {
        guard let url=Bundle.main.url(forResource:"tools",withExtension:"json"),
              let data=try? Data(contentsOf:url), let list=decode(data) as? [JObject] else { return [] }
        return list
    }()
    static func decode(_ data:Data)->Any? { try? JSONSerialization.jsonObject(with:data) }
    static func encode(_ json:Any)->Data {
        (try? JSONSerialization.data(withJSONObject:json,options:[.withoutEscapingSlashes])) ?? Data()
    }
    static func valid(_ name:String,_ args:JObject)->Bool {
        guard let spec=tools.first(where:{$0["name"] as? String == name})?["inputSchema"] as? JObject,
              let fields=spec["properties"] as? [String:JObject] else {return false}
        for key in spec["required"] as? [String] ?? [] where args[key] == nil {return false}
        for (key,value) in args {
            guard let prop=fields[key] else { return false }
            if prop["type"] as? String == "integer" {
                guard let n=value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue==Double(n.intValue),
                      n.intValue >= (prop["minimum"] as? Int ?? 0), n.intValue <= (prop["maximum"] as? Int ?? 0) else {return false}
            } else {
                guard let s=value as? String, !s.contains("\0"),
                      s.unicodeScalars.count >= (prop["minLength"] as? Int ?? 0),
                      s.unicodeScalars.count <= (prop["maxLength"] as? Int ?? 0) else {return false}
            }
        }
        return true
    }
    static func result(_ payload:JObject)->JObject {
        let str=String(decoding:encode(payload),as:UTF8.self)
        return ["content":[["type":"text","text":str]],"isError":payload["error"] != nil]
    }
}

// Each stdio process owns a fresh, opaque connection ID. It never opens a document.
final class MCPBridge {
    let id=UUID().uuidString
    var client="MCP"
    var state=0
    var contacted=false
    let endpoint:String
    init(_ endpoint:String = QYProtocol.name){ self.endpoint=endpoint }
    func relay(_ name:String,_ args:JObject)->JObject {
        let offline:JObject=["error":"editor_unavailable","hint":"请先打开晴雨貳号，再重试连接。"]
        guard let port=CFMessagePortCreateRemote(nil,endpoint as CFString) else {return offline}
        let packet:JObject=["session":id,"client":client,"name":name,"args":args]
        var data:Unmanaged<CFData>?
        let code=CFMessagePortSendRequest(port,1,QYProtocol.encode(packet) as CFData,1,4,
                                          CFRunLoopMode.defaultMode.rawValue,&data)
        guard code==kCFMessagePortSuccess,let d=data?.takeRetainedValue(),
              let reply=QYProtocol.decode(d as Data) as? JObject else {return offline}
        return reply
    }
    func handle(_ raw:Data)->JObject? {
        func fail(_ code:Int,_ message:String,_ id:Any=NSNull())->JObject {
            ["jsonrpc":"2.0","id":id,"error":["code":code,"message":message]]
        }
        guard let object=QYProtocol.decode(raw) else {return fail(-32700,"Parse error")}
        guard let q=object as? JObject,q["jsonrpc"] as? String=="2.0" else {return fail(-32600,"Invalid request")}
        if q["method"]==nil && (q["result"] != nil || q["error"] != nil) {return nil}
        guard let m=q["method"] as? String else {return fail(-32600,"Invalid request")}
        guard let callID=q["id"] else {
            if m=="notifications/initialized" && state==1 {state=2}
            return nil
        }
        guard callID is String || (callID is NSNumber && CFGetTypeID(callID as CFTypeRef) != CFBooleanGetTypeID()) else {return fail(-32600,"Invalid id")}
        if q["params"] != nil && !(q["params"] is JObject) {return fail(-32602,"Invalid params",callID)}
        let params=q["params"] as? JObject ?? [:]
        let value:JObject
        if m=="ping" { value=[:] }
        else if m=="initialize" {
            guard state==0, let version=params["protocolVersion"] as? String else {return fail(-32602,"Invalid initialization",callID)}
            let rawName=(params["clientInfo"] as? JObject)?["name"] as? String ?? "MCP"
            client=String(rawName.prefix(36))
            value=["protocolVersion":QYProtocol.versions.contains(version) ? version : QYProtocol.versions[0],
                   "capabilities":["tools":["listChanged":false]],
                   "serverInfo":["name":"qingyu","version":"1.3.0"],
                   "instructions":"Call qingyu_connect for permission. Only read approved text. Proposals require review in Qingyu. Do not bypass it with filesystem tools."]
            state=1
        } else if state != 2 {return fail(-32002,"Not initialized",callID)}
        else if m=="tools/list" {value=["tools":QYProtocol.tools]}
        else if m=="tools/call" {
            guard let name=params["name"] as? String,
                  let args=(params["arguments"] ?? JObject()) as? JObject,
                  QYProtocol.valid(name,args) else {return fail(-32602,"Invalid tool or arguments",callID)}
            if name=="qingyu_connect" {contacted=true}
            value=QYProtocol.result(relay(name,args))
        } else {return fail(-32601,"Method not found",callID)}
        return ["jsonrpc":"2.0","id":callID,"result":value]
    }
    func run(){
        signal(SIGPIPE,SIG_IGN)
        defer { if contacted { _=relay("qingyu_disconnect",[:]) } }
        var line=Data()
        while true {
            let chunk=FileHandle.standardInput.availableData
            if chunk.isEmpty {return}
            for b in chunk {
                if b==10 {
                    if !line.isEmpty, let reply=handle(line) {
                        do {try FileHandle.standardOutput.write(contentsOf:QYProtocol.encode(reply)+Data([10]))}
                        catch {return}
                    }
                    line.removeAll(keepingCapacity:true)
                } else if line.count<512*1024 {line.append(b)} else {return}
            }
        }
    }
}
