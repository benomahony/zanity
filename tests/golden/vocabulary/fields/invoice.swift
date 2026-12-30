struct Invoice { let clientId: String; var clientName = ""
  func f() { let client = 1 } }
enum Kind { case client, other }
protocol P { var clientRef: String { get } }
