fun leave(response: HttpServletResponse, next: String) {
    response.sendRedirect(next)
}

suspend fun leaveKtor(call: ApplicationCall, next: String) {
    call.respondRedirect(next)
}

fun home(response: HttpServletResponse, next: String) {
    response.sendRedirect("/home")
}

fun homeChecked(response: HttpServletResponse, next: String) {
    val target = if (next.startsWith("/")) next else "/home"
    response.sendRedirect(target)
}
