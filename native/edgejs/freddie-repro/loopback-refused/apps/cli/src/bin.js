try {
  const response = await fetch('http://127.0.0.1:9/')
  console.log('FETCH_OK ' + response.status)
} catch (error) {
  console.log('FETCH_REFUSED ' + String(error.message).slice(0, 120))
}
