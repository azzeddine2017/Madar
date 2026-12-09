/*
* Test Upstream App: tests/dummy_upstream.ring
* Description: Minimal HTTPLib backend application on port 3000 representing
*              the protected target service behind MadarSentinel.
*/

load "httplib.ring"

oServer = NULL

func main() {
    oServer = new Server()

    oServer.route(:Get, "/api/v2/products", func {
        ? "[UPSTREAM 3000] Served GET /api/v2/products"
        oServer.response().setStatus(200)
        oServer.setContent('{"upstream":"dummy_app_3000","products":[{"id":1,"name":"Madar Core"},{"id":2,"name":"Sentinel Shield"}]}', "application/json")
    })

    oServer.route(:Post, "/api/chat", func {
        cBody = oServer.request().body()
        ? "[UPSTREAM 3000] Served POST /api/chat"
        oServer.response().setStatus(200)
        oServer.setContent('{"upstream":"dummy_app_3000","reply":"Hello from protected chat backend!"}', "application/json")
    })

    oServer.route(:Get, "/api/read", func {
        ? "[UPSTREAM 3000] Served GET /api/read"
        oServer.response().setStatus(200)
        oServer.setContent('{"upstream":"dummy_app_3000","file":"public_readme.txt","content":"Welcome"}', "application/json")
    })

    ? "Dummy Upstream App listening on http://127.0.0.1:3000"
    oServer.listen("127.0.0.1", 3000)
}

