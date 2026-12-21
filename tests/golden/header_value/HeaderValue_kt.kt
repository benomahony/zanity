fun setDownloadName(response: HttpServletResponse, filename: String) {
    response.setHeader("Content-Disposition", filename)
}

fun addDownloadName(response: HttpServletResponse, filename: String) {
    response.addHeader("Content-Disposition", filename)
}

fun fixedDownloadName(response: HttpServletResponse, filename: String) {
    response.setHeader("Content-Disposition", "attachment; filename=result.txt")
}

fun checkedDownloadName(response: HttpServletResponse, filename: String) {
    val checked = filename.replace("\r", "").replace("\n", "")
    response.setHeader("Content-Disposition", checked)
}
