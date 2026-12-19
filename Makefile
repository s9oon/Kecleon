IMAGE ?= registry/kecleon-gameserver
TAG ?= latest

.PHONY: help image push load fleet clean

help:
	@echo "usage: make <target> [IMAGE=...] [TAG=...]"
	@echo ""
	@echo "  image   build $(IMAGE):$(TAG) from game/Dockerfile"
	@echo "  push    push $(IMAGE):$(TAG) to the registry"
	@echo "  load    import $(IMAGE):$(TAG) into the local k3s containerd"
	@echo "  fleet   kubectl apply -f infra/fleet.yaml"
	@echo "  clean   remove $(IMAGE):$(TAG) locally"
	@echo ""
	@echo "current: IMAGE=$(IMAGE) TAG=$(TAG)"

image:
	docker build -f game/Dockerfile -t $(IMAGE):$(TAG) game

push:
	docker push $(IMAGE):$(TAG)

load:
	docker save $(IMAGE):$(TAG) | sudo k3s ctr images import -

fleet:
	kubectl apply -f infra/fleet.yaml

clean:
	docker image rm $(IMAGE):$(TAG)
