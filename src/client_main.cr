require "./selen/version"
require "./selen/client/client"

client = Selen::Client::SelenClient.new
client.run
